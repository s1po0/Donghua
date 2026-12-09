// Environment - the things that make the island look like a place instead of
// a lump of coloured geometry: grass, pines, rock outcrops, drifting clouds,
// birds and water that actually reflects the sky.

import * as THREE from './vendor/three.module.js';
import { heightAt } from './world.js';

// ---------------------------------------------------------------------------
// Wind (shared by every foliage shader)
// ---------------------------------------------------------------------------

function windify(material, { strength = 0.16, speed = 1.1 } = {}) {
  material.onBeforeCompile = (shader) => {
    shader.uniforms.uWindTime = { value: 0 };
    shader.uniforms.uWindStrength = { value: strength };
    material.userData.shader = shader;
    shader.vertexShader = shader.vertexShader
      .replace('#include <common>', `#include <common>
        uniform float uWindTime;
        uniform float uWindStrength;`)
      .replace('#include <begin_vertex>', `#include <begin_vertex>
        // Bend from the base (local y = 0) upwards.
        float h = max(transformed.y, 0.0);
        vec4 worldish = modelMatrix * vec4(transformed, 1.0);
        float phase = uWindTime * 1.6 + worldish.x * 0.12 + worldish.z * 0.09;
        float bend = sin(phase) * 0.6 + sin(phase * 2.3 + 1.4) * 0.4;
        transformed.x += bend * uWindStrength * h;
        transformed.z += bend * uWindStrength * h * 0.55;`);
  };
  material.customProgramCacheKey = () => `wind-${strength}`;
  return material;
}

export function tickWind(materials, t) {
  for (const m of materials) {
    const sh = m.userData.shader;
    if (sh) sh.uniforms.uWindTime.value = t;
  }
}

// ---------------------------------------------------------------------------
// Ground detail: grass tufts and pines from instanced meshes
// ---------------------------------------------------------------------------

function grassTexture() {
  const s = 128;
  const c = document.createElement('canvas');
  c.width = c.height = s;
  const g = c.getContext('2d');
  g.clearRect(0, 0, s, s);
  // A tuft of blades.
  for (let i = 0; i < 26; i++) {
    const x = 10 + Math.random() * (s - 20);
    const w = 2 + Math.random() * 3;
    const h = s * (0.45 + Math.random() * 0.52);
    const hue = 90 + Math.random() * 40;
    g.strokeStyle = `hsl(${hue}, ${38 + Math.random() * 22}%, ${22 + Math.random() * 26}%)`;
    g.lineWidth = w;
    g.beginPath();
    g.moveTo(x, s);
    g.quadraticCurveTo(x + (Math.random() - 0.5) * 26, s - h * 0.55, x + (Math.random() - 0.5) * 46, s - h);
    g.stroke();
  }
  const tex = new THREE.CanvasTexture(c);
  tex.colorSpace = THREE.SRGBColorSpace;
  return tex;
}

function needleTexture() {
  const s = 256;
  const c = document.createElement('canvas');
  c.width = c.height = s;
  const g = c.getContext('2d');
  g.clearRect(0, 0, s, s);
  // A tall pine silhouette with layered branches.
  const cx = s / 2;
  const try1 = 0.06, base = s * 0.97;
  for (let layer = 0; layer < 7; layer++) {
    const t = layer / 6;
    const y = base - t * (base - s * try1);
    const halfW = (1 - t) * s * 0.42 + 8;
    const grd = g.createLinearGradient(cx - halfW, y, cx + halfW, y);
    grd.addColorStop(0, '#132a1c');
    grd.addColorStop(0.5, '#265038');
    grd.addColorStop(1, '#132a1c');
    g.fillStyle = grd;
    g.beginPath();
    g.moveTo(cx, y - s * 0.20);
    g.lineTo(cx + halfW, y + s * 0.045);
    g.lineTo(cx - halfW, y + s * 0.045);
    g.closePath();
    g.fill();
    // Needle fringe.
    for (let i = 0; i < 40; i++) {
      const f = Math.random();
      const px = cx + (f - 0.5) * halfW * 2;
      const py = y + s * 0.045 - Math.random() * s * 0.03;
      g.strokeStyle = `rgba(${20 + Math.random() * 30}, ${60 + Math.random() * 40}, ${34 + Math.random() * 26}, 0.9)`;
      g.lineWidth = 1;
      g.beginPath();
      g.moveTo(px, py);
      g.lineTo(px + (Math.random() - 0.5) * 12, py + Math.random() * 12);
      g.stroke();
    }
  }
  // Trunk
  g.fillStyle = '#2a1c14';
  g.fillRect(cx - 4, base - s * 0.10, 8, s * 0.10);
  const tex = new THREE.CanvasTexture(c);
  tex.colorSpace = THREE.SRGBColorSpace;
  return tex;
}

/**
 * Scatters grass tufts and pines over the island, skipping water, cliffs and
 * snow, and thinning out near the map edge.
 */
export function scatterFoliage(world, { half, seaLevel = 0, peak = 420 } = {}) {
  const group = new THREE.Group();
  group.name = 'Foliage';
  const windMats = [];

  const snowLine = seaLevel + peak * 0.66;
  const attempts = 90000;
  const grassXf = [];
  const pineXf = [];

  for (let i = 0; i < attempts; i++) {
    const a = Math.random() * Math.PI * 2;
    const r = Math.sqrt(Math.random()) * half * 0.94;
    const x = Math.cos(a) * r;
    const z = Math.sin(a) * r;
    const h = heightAt(world, x, z);
    if (h < seaLevel + 1.5 || h > snowLine) continue;

    // Slope test from finite differences.
    const hx = heightAt(world, x + 3, z);
    const hz = heightAt(world, x, z + 3);
    const slope = Math.hypot(hx - h, hz - h) / 3;
    if (slope > 1.1) continue;

    // Denser on the lower slopes, thinner high up and right at the shore.
    const alt = (h - seaLevel) / peak;
    const density = alt < 0.06 ? 0.25 : (alt > 0.55 ? 0.35 : 1.0);
    if (Math.random() > density) continue;

    if (alt > 0.03 && alt < 0.62 && Math.random() < 0.34) {
      pineXf.push([x, h, z, 0.75 + Math.random() * 0.9, Math.random() * Math.PI]);
    } else {
      grassXf.push([x, h, z, 0.7 + Math.random() * 0.9, Math.random() * Math.PI]);
    }
  }

  // --- Grass: two crossed quads per tuft, instanced ---
  if (grassXf.length) {
    const gTex = grassTexture();
    const gMat = windify(new THREE.MeshStandardMaterial({
      map: gTex,
      transparent: true,
      alphaTest: 0.34,
      side: THREE.DoubleSide,
      roughness: 0.9,
      depthWrite: true,
    }), { strength: 0.14, speed: 1.2 });
    windMats.push(gMat);

    // Cross geometry: two planes at 90 degrees.
    const geo = new THREE.BufferGeometry();
    const w = 1.5, hgt = 1.6;
    const pos = [];
    const uv = [];
    const nor = [];
    for (const rot of [0, Math.PI / 2]) {
      const dx = Math.cos(rot) * w * 0.5;
      const dz = Math.sin(rot) * w * 0.5;
      pos.push(-dx, 0, -dz, dx, 0, dz, dx, hgt, dz, -dx, hgt, -dz);
      uv.push(0, 0, 1, 0, 1, 1, 0, 1);
      for (let k = 0; k < 4; k++) nor.push(Math.sin(rot), 0, Math.cos(rot));
    }
    geo.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3));
    geo.setAttribute('uv', new THREE.Float32BufferAttribute(uv, 2));
    geo.setAttribute('normal', new THREE.Float32BufferAttribute(nor, 3));
    geo.setIndex([0, 1, 2, 0, 2, 3, 4, 5, 6, 4, 6, 7]);

    const inst = new THREE.InstancedMesh(geo, gMat, grassXf.length);
    const m = new THREE.Matrix4();
    const q = new THREE.Quaternion();
    const sc = new THREE.Vector3();
    const p = new THREE.Vector3();
    grassXf.forEach(([x, y, z, s, ry], i) => {
      p.set(x, y - 0.1, z);
      q.setFromAxisAngle(new THREE.Vector3(0, 1, 0), ry);
      sc.set(s, s, s);
      m.compose(p, q, sc);
      inst.setMatrixAt(i, m);
    });
    inst.instanceMatrix.needsUpdate = true;
    inst.castShadow = false;
    inst.receiveShadow = true;
    inst.name = 'Grass';
    group.add(inst);
  }

  // --- Pines: a cone with a card look, instanced ---
  if (pineXf.length) {
    const pTex = needleTexture();
    const pMat = windify(new THREE.MeshStandardMaterial({
      map: pTex,
      transparent: true,
      alphaTest: 0.3,
      side: THREE.DoubleSide,
      roughness: 0.85,
    }), { strength: 0.045, speed: 0.8 });
    windMats.push(pMat);

    // A cone with the card texture wrapped around it reads as a tree from
    // every angle and costs one draw call.
    const geo = new THREE.ConeGeometry(3.4, 13.5, 8, 3, true);
    geo.translate(0, 6.75, 0);
    const inst = new THREE.InstancedMesh(geo, pMat, pineXf.length);
    const m = new THREE.Matrix4();
    const q = new THREE.Quaternion();
    const sc = new THREE.Vector3();
    const p = new THREE.Vector3();
    pineXf.forEach(([x, y, z, s, ry], i) => {
      p.set(x, y - 0.4, z);
      q.setFromAxisAngle(new THREE.Vector3(0, 1, 0), ry);
      sc.set(s, s * (0.85 + Math.random() * 0.4), s);
      m.compose(p, q, sc);
      inst.setMatrixAt(i, m);
    });
    inst.instanceMatrix.needsUpdate = true;
    inst.castShadow = true;
    inst.receiveShadow = true;
    inst.name = 'Pines';
    group.add(inst);
  }

  group.userData.windMaterials = windMats;
  group.userData.counts = { grass: grassXf.length, pines: pineXf.length };
  return group;
}

// ---------------------------------------------------------------------------
// Rock outcrops
// ---------------------------------------------------------------------------

export function scatterRocks(world, { half, seaLevel = 0, count = 260 } = {}) {
  const group = new THREE.Group();
  group.name = 'Rocks';
  const mat = new THREE.MeshStandardMaterial({ color: 0x6b665e, roughness: 0.95, flatShading: true });
  const geo = new THREE.IcosahedronGeometry(1, 0);

  const inst = new THREE.InstancedMesh(geo, mat, count);
  const m = new THREE.Matrix4();
  const q = new THREE.Quaternion();
  const e = new THREE.Euler();
  const sc = new THREE.Vector3();
  const p = new THREE.Vector3();
  let placed = 0;
  let guard = 0;
  while (placed < count && guard++ < count * 40) {
    const a = Math.random() * Math.PI * 2;
    const r = Math.sqrt(Math.random()) * half * 0.96;
    const x = Math.cos(a) * r;
    const z = Math.sin(a) * r;
    const h = heightAt(world, x, z);
    if (h < seaLevel - 1) continue;
    const size = 2.5 + Math.random() * 9;
    p.set(x, h - size * 0.25, z);
    e.set(Math.random() * 0.5, Math.random() * Math.PI, Math.random() * 0.5);
    q.setFromEuler(e);
    sc.set(size, size * (0.55 + Math.random() * 0.5), size * (0.8 + Math.random() * 0.4));
    m.compose(p, q, sc);
    inst.setMatrixAt(placed, m);
    placed++;
  }
  inst.count = placed;
  inst.instanceMatrix.needsUpdate = true;
  inst.castShadow = true;
  inst.receiveShadow = true;
  group.add(inst);
  return group;
}

// ---------------------------------------------------------------------------
// Clouds and birds - the "living sky"
// ---------------------------------------------------------------------------

export function buildClouds({ count = 90, extent = 3600, height = 520 } = {}) {
  const group = new THREE.Group();
  group.name = 'Clouds';

  const canvas = document.createElement('canvas');
  canvas.width = canvas.height = 128;
  const ctx = canvas.getContext('2d');
  const grd = ctx.createRadialGradient(64, 64, 4, 64, 64, 62);
  grd.addColorStop(0, 'rgba(255,255,255,0.95)');
  grd.addColorStop(0.45, 'rgba(240,246,252,0.55)');
  grd.addColorStop(1, 'rgba(230,240,250,0)');
  ctx.fillStyle = grd;
  ctx.fillRect(0, 0, 128, 128);
  const tex = new THREE.CanvasTexture(canvas);

  const mat = new THREE.SpriteMaterial({
    map: tex,
    transparent: true,
    depthWrite: false,
    opacity: 0.5,
    color: 0xf2f7fc,
  });

  const sprites = [];
  for (let i = 0; i < count; i++) {
    const s = new THREE.Sprite(mat.clone());
    s.material.opacity = 0.18 + Math.random() * 0.42;
    const size = 180 + Math.random() * 420;
    s.scale.set(size, size * (0.35 + Math.random() * 0.3), 1);
    s.position.set(
      (Math.random() - 0.5) * extent,
      height + (Math.random() - 0.5) * 260,
      (Math.random() - 0.5) * extent,
    );
    s.userData.drift = 1.5 + Math.random() * 4.0;
    group.add(s);
    sprites.push(s);
  }

  group.userData.tick = (dt, t) => {
    for (const s of sprites) {
      s.position.x += s.userData.drift * dt;
      if (s.position.x > extent * 0.5) s.position.x -= extent;
    }
  };
  return group;
}

export function buildBirds({ count = 26, extent = 700, height = 260 } = {}) {
  const group = new THREE.Group();
  group.name = 'Birds';

  const mat = new THREE.MeshStandardMaterial({ color: 0x1a1c22, roughness: 0.8 });
  const wingGeo = new THREE.PlaneGeometry(4.2, 1.0);
  const bodyGeo = new THREE.ConeGeometry(0.5, 3.2, 5);
  bodyGeo.rotateX(Math.PI / 2);

  const birds = [];
  for (let i = 0; i < count; i++) {
    const b = new THREE.Group();
    b.add(new THREE.Mesh(bodyGeo, mat));
    const lw = new THREE.Mesh(wingGeo, mat);
    lw.position.set(-2.4, 0, 0);
    const rw = new THREE.Mesh(wingGeo, mat);
    rw.position.set(2.4, 0, 0);
    b.add(lw, rw);

    b.userData = {
      radius: extent * (0.3 + Math.random() * 0.7),
      speed: 0.10 + Math.random() * 0.12,
      phase: Math.random() * Math.PI * 2,
      height: height + (Math.random() - 0.5) * 120,
      lw, rw,
      flap: 5 + Math.random() * 4,
    };
    group.add(b);
    birds.push(b);
  }

  group.userData.tick = (dt, t) => {
    for (const b of birds) {
      const u = b.userData;
      const a = t * u.speed + u.phase;
      const bob = Math.sin(a * 2.0) * 12;
      b.position.set(
        Math.cos(a) * u.radius,
        u.height + bob,
        Math.sin(a) * u.radius,
      );
      b.rotation.y = -a + Math.PI / 2;
      b.rotation.z = Math.sin(a * 1.4) * 0.22;
      const flap = Math.sin(t * u.flap + u.phase) * 0.65;
      u.lw.rotation.z = flap;
      u.rw.rotation.z = -flap;
    }
  };
  return group;
}
