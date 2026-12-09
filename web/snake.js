// Snake - a fully procedural 3D serpent for the "Spirit Beast" set.
//
// The body is a tube that follows a travelling sine wave, so the whole animal
// is one skinned-looking mesh that swims through the air. The head, eyes,
// tongue and a crown of golden horns are primitives parented to the tip.
//
// Everything is driven by `update(t)`, so the motion is deterministic and the
// snake can be dropped into any shot.

import * as THREE from './vendor/three.module.js';

const SEGMENTS = 96;
const RADIAL = 12;

/**
 * Builds a serpent of `length` segments and `radius` thickness.
 * Returns a Group with `update(t, dt)` attached to userData.
 */
export function buildSnake({ radius = 1.5, length = 90, skin = 0x1f6b4a, belly = 0xc8d8a8 } = {}) {
  const group = new THREE.Group();
  group.name = 'SpiritSnake';

  const bodyGeo = new THREE.BufferGeometry();
  const verts = new Float32Array(SEGMENTS * RADIAL * 3);
  const uvs = new Float32Array(SEGMENTS * RADIAL * 2);
  const idx = [];

  for (let i = 0; i < SEGMENTS; i++) {
    for (let j = 0; j < RADIAL; j++) {
      const o = (i * RADIAL + j) * 2;
      uvs[o] = i / (SEGMENTS - 1);
      uvs[o + 1] = j / RADIAL;
    }
  }
  for (let i = 0; i < SEGMENTS - 1; i++) {
    for (let j = 0; j < RADIAL; j++) {
      const a = i * RADIAL + j;
      const b = i * RADIAL + ((j + 1) % RADIAL);
      const c = (i + 1) * RADIAL + j;
      const d = (i + 1) * RADIAL + ((j + 1) % RADIAL);
      idx.push(a, c, b, b, c, d);
    }
  }
  bodyGeo.setAttribute('position', new THREE.BufferAttribute(verts, 3));
  bodyGeo.setAttribute('uv', new THREE.BufferAttribute(uvs, 2));
  bodyGeo.setIndex(idx);

  // Scale pattern + iridescence, procedurally drawn in the shader.
  const bodyMat = new THREE.MeshStandardMaterial({
    color: skin,
    roughness: 0.42,
    metalness: 0.25,
    flatShading: false,
  });
  bodyMat.onBeforeCompile = (shader) => {
    shader.uniforms.uBelly = { value: new THREE.Color(belly) };
    shader.fragmentShader = shader.fragmentShader
      .replace('#include <common>', `#include <common>
        uniform vec3 uBelly;
        varying vec2 vSnakeUv;`)
      .replace('#include <color_fragment>', `#include <color_fragment>
        // Diamond scales: two offset triangular lattices.
        vec2 sc = vec2(vSnakeUv.x * 220.0, vSnakeUv.y * 12.0);
        float d1 = abs(fract(sc.x + sc.y) - 0.5);
        float d2 = abs(fract(sc.x - sc.y) - 0.5);
        float scale = min(d1, d2);
        float dark = smoothstep(0.0, 0.12, scale);
        diffuseColor.rgb *= mix(0.55, 1.15, dark);
        // Pale belly along the underside (uv.y runs around the tube).
        float bellyMask = smoothstep(0.32, 0.05, abs(vSnakeUv.y - 0.75));
        diffuseColor.rgb = mix(diffuseColor.rgb, uBelly, bellyMask * 0.85);
        // A jade glow along the spine.
        float spine = smoothstep(0.14, 0.0, abs(vSnakeUv.y - 0.25));
        diffuseColor.rgb += vec3(0.10, 0.45, 0.28) * spine * 0.8;`);
    shader.vertexShader = shader.vertexShader
      .replace('#include <common>', `#include <common>
        varying vec2 vSnakeUv;`)
      .replace('#include <begin_vertex>', `#include <begin_vertex>
        vSnakeUv = uv;`);
  };
  bodyMat.customProgramCacheKey = () => 'snake-body';

  const body = new THREE.Mesh(bodyGeo, bodyMat);
  body.castShadow = true;
  body.frustumCulled = false;
  group.add(body);

  // --- Head ---------------------------------------------------------------
  const head = new THREE.Group();
  head.name = 'SnakeHead';
  const headMat = new THREE.MeshStandardMaterial({ color: skin, roughness: 0.35, metalness: 0.3 });

  const skull = new THREE.Mesh(new THREE.SphereGeometry(radius * 1.5, 16, 12), headMat);
  skull.scale.set(1.25, 0.85, 1.9);
  skull.castShadow = true;
  head.add(skull);

  // Snout
  const snout = new THREE.Mesh(new THREE.SphereGeometry(radius * 0.95, 12, 10), headMat);
  snout.scale.set(1.0, 0.62, 1.5);
  snout.position.set(0, -radius * 0.28, radius * 2.1);
  head.add(snout);

  // Eyes: burning gold with slit pupils
  const eyeMat = new THREE.MeshStandardMaterial({
    color: 0x120a00, emissive: new THREE.Color(0xffb01e), emissiveIntensity: 9, roughness: 0.1,
  });
  for (const side of [-1, 1]) {
    const eye = new THREE.Mesh(new THREE.SphereGeometry(radius * 0.44, 12, 10), eyeMat);
    eye.position.set(side * radius * 0.92, radius * 0.55, radius * 1.05);
    head.add(eye);

    const pupil = new THREE.Mesh(
      new THREE.SphereGeometry(radius * 0.2, 8, 8),
      new THREE.MeshBasicMaterial({ color: 0x000000 }),
    );
    pupil.scale.set(0.45, 1.6, 1);
    pupil.position.set(side * radius * 1.16, radius * 0.57, radius * 1.24);
    head.add(pupil);

    // Horn
    const horn = new THREE.Mesh(
      new THREE.ConeGeometry(radius * 0.26, radius * 2.2, 8),
      new THREE.MeshStandardMaterial({ color: 0xe8c86a, metalness: 0.9, roughness: 0.22 }),
    );
    horn.position.set(side * radius * 0.5, radius * 1.1, -radius * 0.2);
    horn.rotation.set(0.5, 0, side * 0.4);
    horn.castShadow = true;
    head.add(horn);
  }

  // Tongue: forked, flickering
  const tongueMat = new THREE.MeshStandardMaterial({
    color: 0xb01f45, emissive: new THREE.Color(0x8c0a24), emissiveIntensity: 0.7, roughness: 0.5,
  });
  const tongue = new THREE.Group();
  const tMain = new THREE.Mesh(new THREE.CylinderGeometry(radius * 0.06, radius * 0.05, radius * 1.6, 6), tongueMat);
  tMain.rotation.x = Math.PI / 2;
  tongue.add(tMain);
  for (const side of [-1, 1]) {
    const fork = new THREE.Mesh(new THREE.CylinderGeometry(radius * 0.035, radius * 0.02, radius * 0.8, 5), tongueMat);
    fork.rotation.set(Math.PI / 2, 0, side * 0.5);
    fork.position.set(side * radius * 0.2, 0, radius * 0.95);
    tongue.add(fork);
  }
  tongue.position.set(0, -radius * 0.42, radius * 2.9);
  head.add(tongue);

  // Jaw line: a darker crease under the head
  const jaw = new THREE.Mesh(
    new THREE.BoxGeometry(radius * 1.9, radius * 0.12, radius * 2.4),
    new THREE.MeshStandardMaterial({ color: 0x0d2b1e, roughness: 0.9 }),
  );
  jaw.position.set(0, -radius * 0.52, radius * 1.4);
  head.add(jaw);

  group.add(head);

  // --- Spine spikes -------------------------------------------------------
  const spikeMat = new THREE.MeshStandardMaterial({ color: 0x2a8a5e, roughness: 0.4, metalness: 0.5 });
  const spikes = [];
  for (let i = 2; i < SEGMENTS - 6; i += 4) {
    const spike = new THREE.Mesh(new THREE.ConeGeometry(radius * 0.22, radius * 0.9, 5), spikeMat);
    group.add(spike);
    spikes.push({ mesh: spike, index: i });
  }

  const state = { t: 0 };

  // Path of the body: a travelling wave, so the snake swims.
  function pointAt(i, t) {
    const u = i / (SEGMENTS - 1);
    const x = Math.sin(u * 6.2 + t * 1.35) * length * 0.30 * u;
    const y = Math.sin(u * 3.9 - t * 0.85) * length * 0.16 * u + Math.sin(u * 10.0 + t * 2.1) * 4;
    const z = -u * length;
    return new THREE.Vector3(x, y, z);
  }

  const up = new THREE.Vector3(0, 1, 0);
  const tmpA = new THREE.Vector3();
  const tmpB = new THREE.Vector3();
  const tangent = new THREE.Vector3();
  const normal = new THREE.Vector3();
  const binormal = new THREE.Vector3();

  group.userData.update = (t) => {
    state.t = t;
    const pos = bodyGeo.attributes.position.array;

    for (let i = 0; i < SEGMENTS; i++) {
      const u = i / (SEGMENTS - 1);
      // Taper: thick at the head, needle-thin at the tail.
      const r = radius * (0.35 + 0.65 * Math.pow(1 - u, 0.6));

      const p = pointAt(i, t);
      tmpA.copy(pointAt(Math.min(i + 1, SEGMENTS - 1), t)).sub(pointAt(Math.max(i - 1, 0), t)).normalize();
      tangent.copy(tmpA);
      normal.crossVectors(up, tangent).normalize();
      if (normal.lengthSq() < 0.001) normal.set(1, 0, 0);
      binormal.crossVectors(tangent, normal).normalize();

      for (let j = 0; j < RADIAL; j++) {
        const a = (j / RADIAL) * Math.PI * 2;
        tmpB.copy(normal).multiplyScalar(Math.cos(a) * r)
          .addScaledVector(binormal, Math.sin(a) * r);
        const o = (i * RADIAL + j) * 3;
        pos[o] = p.x + tmpB.x;
        pos[o + 1] = p.y + tmpB.y;
        pos[o + 2] = p.z + tmpB.z;
      }
    }
    bodyGeo.attributes.position.needsUpdate = true;
    bodyGeo.computeVertexNormals();
    bodyGeo.computeBoundingSphere();

    // Head rides the tip and leans into the curve.
    const hp = pointAt(0, t);
    head.position.copy(hp);
    const ahead = pointAt(2, t);
    const look = ahead.clone().sub(hp);
    if (look.lengthSq() > 0.0001) {
      const m = new THREE.Matrix4().lookAt(new THREE.Vector3(), look, up);
      head.quaternion.setFromRotationMatrix(m);
    }

    // Spikes sit on the spine and sway.
    for (const s of spikes) {
      const p = pointAt(s.index, t);
      s.mesh.position.copy(p).add(new THREE.Vector3(0, radius * 0.72, 0));
      s.mesh.rotation.z = Math.sin(t * 2 + s.index) * 0.12;
    }

    // Flick the tongue.
    const flick = (Math.sin(t * 6.0) > 0.55) ? 1 : 0;
    tongue.scale.z = 0.6 + flick * 0.9;
    tongue.rotation.x = Math.sin(t * 5.0) * 0.15;
  };

  group.userData.update(0);
  return group;
}

/**
 * A dragon-ish variant: same body with fins and a bigger crest, used for the
 * sky of shot 1.
 */
export function buildSerpent({ scale = 1, color = 0x1f6b4a } = {}) {
  const s = buildSnake({ radius: 1.5 * scale, length: 90 * scale, skin: color });
  s.scale.setScalar(1);
  return s;
}
