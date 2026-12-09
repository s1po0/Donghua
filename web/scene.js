// Scene - builds the island mesh plus all of the episode's props in three.js.
// This mirrors scripts/fallback_terrain.gd and scripts/props.gd so the web
// build shows the same world as the Godot build.

import * as THREE from './vendor/three.module.js';
import { heightAt } from './world.js';

// Ground colours picked to match the Godot procedural textures.
const GROUND = {
  grass: new THREE.Color(0x4e6b3f),
  rock: new THREE.Color(0x6a6560),
  sand: new THREE.Color(0xb9a882),
  snow: new THREE.Color(0xe8eef2),
  moss: new THREE.Color(0x3e5a46),
  seabed: new THREE.Color(0x24382f),
};

const SEA = 0;
const PEAK = 420;

// ---------------------------------------------------------------------------
// Terrain
// ---------------------------------------------------------------------------

/**
 * Builds the island as a single indexed mesh with per-vertex colours.
 * `step` = metres between vertices.
 */
export function buildTerrain(world, step = 4) {
  const { heights, size } = world;
  const n = Math.floor((size - 1) / step) + 1;
  const half = size * 0.5;

  const positions = new Float32Array(n * n * 3);
  const colors = new Float32Array(n * n * 3);
  const indices = new Uint32Array((n - 1) * (n - 1) * 6);

  const snowLine = SEA + PEAK * 0.72;
  const mossLine = SEA + PEAK * 0.55;
  const sandLine = SEA + 3.5;

  let p = 0;
  let c = 0;
  const tmp = new THREE.Color();
  const rockCol = GROUND.rock;
  const grassCol = GROUND.grass;
  const snowCol = GROUND.snow;
  const mossCol = GROUND.moss;
  const sandCol = GROUND.sand;
  const bedCol = GROUND.seabed;

  // Slope from neighbouring samples, for the rock blend.
  for (let zi = 0; zi < n; zi++) {
    const z = -half + zi * step;
    for (let xi = 0; xi < n; xi++) {
      const x = -half + xi * step;
      const h = heights[Math.min(size - 1, Math.round((zi * step))) * size +
        Math.min(size - 1, Math.round(xi * step))];

      positions[p++] = x;
      positions[p++] = h;
      positions[p++] = z;

      // Slope: sample two neighbours a few metres away.
      const hx = heightAt(world, x + 3, z);
      const hz = heightAt(world, x, z + 3);
      const slope = Math.min(Math.hypot(hx - h, hz - h) / 3, 1);

      if (h < SEA + 0.4) {
        tmp.copy(bedCol).lerp(sandCol, Math.max(0, (h - (-26)) / 26) * 0.6);
      } else if (h < sandLine) {
        tmp.copy(sandCol);
      } else if (h > snowLine) {
        tmp.copy(snowCol);
      } else if (h > mossLine) {
        tmp.copy(mossCol);
      } else {
        tmp.copy(grassCol);
      }
      // Cliffs turn to rock, soft break-up with a little noise on the slope.
      const rockMix = Math.min(Math.max((slope - 0.35) * 2.2, 0), 1);
      tmp.lerp(rockCol, rockMix * 0.9);

      // A touch of variation so large areas are not flat.
      const v = 0.92 + ((xi * 7 + zi * 13) % 11) / 40;
      colors[c++] = tmp.r * v;
      colors[c++] = tmp.g * v;
      colors[c++] = tmp.b * v;
    }
  }

  let i = 0;
  for (let z = 0; z < n - 1; z++) {
    for (let x = 0; x < n - 1; x++) {
      const a = z * n + x;
      const b = a + 1;
      const cc = a + n;
      const d = cc + 1;
      indices[i++] = a; indices[i++] = cc; indices[i++] = b;
      indices[i++] = b; indices[i++] = cc; indices[i++] = d;
    }
  }

  const geo = new THREE.BufferGeometry();
  geo.setAttribute('position', new THREE.BufferAttribute(positions, 3));
  geo.setAttribute('color', new THREE.BufferAttribute(colors, 3));
  geo.setIndex(new THREE.BufferAttribute(indices, 1));
  geo.computeVertexNormals();

  const mat = new THREE.MeshStandardMaterial({
    vertexColors: true,
    roughness: 0.92,
    metalness: 0.0,
    flatShading: false,
  });
  // Detail: a triplanar-ish noise break-up + subtle normal perturbation, so the
  // ground is not a flat wash of colour up close.
  mat.onBeforeCompile = (shader) => {
    shader.uniforms.uDetailScale = { value: 0.35 };
    shader.vertexShader = shader.vertexShader
      .replace('#include <common>', `#include <common>
        varying vec3 vWorldPos;`)
      .replace('#include <worldpos_vertex>', `#include <worldpos_vertex>
        vWorldPos = (modelMatrix * vec4(transformed, 1.0)).xyz;`);
    shader.fragmentShader = shader.fragmentShader
      .replace('#include <common>', `#include <common>
        varying vec3 vWorldPos;
        uniform float uDetailScale;
        float hash3(vec3 p) {
          return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453);
        }
        float vnoise(vec3 p) {
          vec3 i = floor(p);
          vec3 f = fract(p);
          f = f * f * (3.0 - 2.0 * f);
          float n000 = hash3(i);
          float n100 = hash3(i + vec3(1,0,0));
          float n010 = hash3(i + vec3(0,1,0));
          float n110 = hash3(i + vec3(1,1,0));
          float n001 = hash3(i + vec3(0,0,1));
          float n101 = hash3(i + vec3(1,0,1));
          float n011 = hash3(i + vec3(0,1,1));
          float n111 = hash3(i + vec3(1,1,1));
          return mix(
            mix(mix(n000, n100, f.x), mix(n010, n110, f.x), f.y),
            mix(mix(n001, n101, f.x), mix(n011, n111, f.x), f.y),
            f.z);
        }`)
      .replace('#include <color_fragment>', `#include <color_fragment>
        float n1 = vnoise(vWorldPos * 0.09);
        float n2 = vnoise(vWorldPos * 0.42);
        float n3 = vnoise(vWorldPos * 2.1);
        float detail = (n1 - 0.5) * 0.42 + (n2 - 0.5) * 0.24 + (n3 - 0.5) * 0.10;
        diffuseColor.rgb *= (1.0 + detail);
        // A hint of moss/lichen speckle on the mid greens.
        float speck = smoothstep(0.72, 0.95, n3) * smoothstep(0.02, 0.4, diffuseColor.g - diffuseColor.r);
        diffuseColor.rgb = mix(diffuseColor.rgb, vec3(0.30, 0.34, 0.16), speck * 0.35);`);
  };
  mat.customProgramCacheKey = () => 'terrain-detail';
  const mesh = new THREE.Mesh(geo, mat);
  mesh.name = 'Terrain';
  mesh.receiveShadow = true;
  mesh.castShadow = false;
  return mesh;
}

// ---------------------------------------------------------------------------
// Water
// ---------------------------------------------------------------------------

export function buildWater(extent) {
  const geo = new THREE.PlaneGeometry(extent, extent, 128, 128);
  const mat = new THREE.ShaderMaterial({
    transparent: true,
    uniforms: {
      uTime: { value: 0 },
      uDeep: { value: new THREE.Color(0x0c1a24) },
      uShallow: { value: new THREE.Color(0x2c5d68) },
      uSky: { value: new THREE.Color(0x9fb6c9) },
      uSunDir: { value: new THREE.Vector3(0.4, 0.7, 0.3).normalize() },
    },
    vertexShader: /* glsl */ `
      uniform float uTime;
      varying vec3 vWorld;
      varying vec2 vUv2;

      float wave(vec2 p, float t) {
        return sin(p.x * 0.06 + t * 0.9) * 0.5
             + sin(p.y * 0.08 - t * 1.1) * 0.4
             + sin((p.x + p.y) * 0.13 + t * 1.7) * 0.25;
      }

      void main() {
        vUv2 = uv;
        vec3 p = position;
        vec4 world = modelMatrix * vec4(p, 1.0);
        world.y += wave(world.xz, uTime) * 0.55;
        vWorld = world.xyz;
        gl_Position = projectionMatrix * viewMatrix * world;
      }
    `,
    fragmentShader: /* glsl */ `
      uniform float uTime;
      uniform vec3 uDeep;
      uniform vec3 uShallow;
      uniform vec3 uSky;
      uniform vec3 uSunDir;
      varying vec3 vWorld;
      varying vec2 vUv2;

      float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

      float vnoise(vec2 p) {
        vec2 i = floor(p), f = fract(p);
        f = f * f * (3.0 - 2.0 * f);
        return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x),
                   mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
      }

      void main() {
        // Two scrolling noise layers fake a moving normal.
        float n1 = vnoise(vWorld.xz * 0.02 + vec2(uTime * 0.05, uTime * 0.03));
        float n2 = vnoise(vWorld.xz * 0.07 - vec2(uTime * 0.09, uTime * 0.06));
        vec3 normal = normalize(vec3((n1 - 0.5) * 0.35 + (n2 - 0.5) * 0.2, 1.0,
                                     (n2 - 0.5) * 0.35 + (n1 - 0.5) * 0.2));

        vec3 viewDir = normalize(cameraPosition - vWorld);
        float fres = pow(1.0 - clamp(dot(viewDir, normal), 0.0, 1.0), 3.0);

        vec3 col = mix(uDeep, uShallow, clamp(n1 * 1.2, 0.0, 1.0));
        col = mix(col, uSky, fres * 0.8);

        // Specular glint.
        vec3 halfV = normalize(viewDir + uSunDir);
        float spec = pow(max(dot(normal, halfV), 0.0), 220.0);
        col += vec3(1.0, 0.95, 0.86) * spec * 2.4;

        // Foam along the crests near the camera.
        float crest = smoothstep(0.62, 0.95, n2);
        float dist = length(cameraPosition - vWorld);
        col = mix(col, vec3(0.88, 0.93, 0.95), crest * 0.18 * (1.0 - smoothstep(0.0, 400.0, dist)));

        gl_FragColor = vec4(col, 0.88 + fres * 0.1);
      }
    `,
  });
  const mesh = new THREE.Mesh(geo, mat);
  mesh.rotation.x = -Math.PI / 2;
  mesh.position.y = SEA;
  mesh.name = 'Lake';
  mesh.userData.material = mat;
  return mesh;
}

// ---------------------------------------------------------------------------
// Materials
// ---------------------------------------------------------------------------

const mat = (color, roughness = 0.85, metalness = 0) =>
  new THREE.MeshStandardMaterial({ color, roughness, metalness });

// Clear-coated lacquer for the red pillars and beams.
const lacquerMat = (color = 0x7a1712) =>
  new THREE.MeshPhysicalMaterial({
    color,
    roughness: 0.28,
    metalness: 0.05,
    clearcoat: 0.9,
    clearcoatRoughness: 0.14,
  });

// Aged bronze / gold for the roof ridges and ornaments.
const goldMat = () =>
  new THREE.MeshStandardMaterial({
    color: 0xd9ae4f,
    roughness: 0.28,
    metalness: 0.95,
    envMapIntensity: 1.4,
  });

const glowMat = (color, intensity = 2.2) =>
  new THREE.MeshStandardMaterial({
    color: 0x111111,
    emissive: new THREE.Color(color),
    emissiveIntensity: intensity,
    roughness: 0.4,
  });

const C = {
  stone: 0x6b6862,
  stoneDark: 0x3d3b38,
  lacquer: 0x7a1712,
  roof: 0x1c1e24,
  gold: 0xd9ae4f,
  wood: 0x33231a,
  skin: 0xdcb89e,
  hair: 0x121016,
};

const boxGeo = new THREE.BoxGeometry(1, 1, 1);

function box(parent, size, pos, material, ry = 0) {
  const m = new THREE.Mesh(boxGeo, material);
  m.scale.set(size[0], size[1], size[2]);
  m.position.set(pos[0], pos[1], pos[2]);
  m.rotation.y = ry;
  m.castShadow = true;
  m.receiveShadow = true;
  parent.add(m);
  return m;
}

function cylinder(parent, rTop, rBot, h, pos, material, seg = 12) {
  const m = new THREE.Mesh(new THREE.CylinderGeometry(rTop, rBot, h, seg, 1), material);
  m.position.set(pos[0], pos[1], pos[2]);
  m.castShadow = true;
  m.receiveShadow = true;
  parent.add(m);
  return m;
}

function sphere(parent, r, pos, material, seg = 14) {
  const m = new THREE.Mesh(new THREE.SphereGeometry(r, seg, Math.max(6, seg >> 1)), material);
  m.position.set(pos[0], pos[1], pos[2]);
  m.castShadow = true;
  parent.add(m);
  return m;
}

// A four-sided pyramid = the body of a Chinese roof.
function pyramid(parent, radius, height, pos, material) {
  const m = new THREE.Mesh(new THREE.ConeGeometry(radius, height, 4, 1), material);
  m.position.set(pos[0], pos[1], pos[2]);
  m.rotation.y = Math.PI / 4;
  m.castShadow = true;
  m.receiveShadow = true;
  parent.add(m);
  return m;
}

// One upturned eave corner.
function eave(parent, pos, length, material, angleDeg, yawDeg) {
  const arm = box(parent, [length, 0.34, 1.6], pos, material);
  arm.rotation.set(0, THREE.MathUtils.degToRad(yawDeg), THREE.MathUtils.degToRad(angleDeg));
  const tip = box(arm, [length * 0.45, 0.3, 1.4], [length * 0.55, 0.9, 0], material);
  tip.rotation.z = THREE.MathUtils.degToRad(angleDeg * 0.8);
}

export function lantern(parent, pos, color = 0xf7b95a, intensity = 1.6, radius = 0.42) {
  const root = new THREE.Group();
  root.position.set(pos[0], pos[1], pos[2]);
  parent.add(root);
  sphere(root, radius, [0, 0, 0], glowMat(color, 2.4), 10);
  box(root, [0.06, 1.2, 0.06], [0, radius + 0.6, 0], mat(C.wood));
  const light = new THREE.PointLight(color, intensity * 24, radius * 14, 2);
  root.add(light);
  return root;
}

// ---------------------------------------------------------------------------
// Palace / pavilion
// ---------------------------------------------------------------------------

export function buildPalace(span = 62, tiers = 3) {
  const root = new THREE.Group();
  root.name = 'Palace';

  const stone = mat(C.stone, 0.92);
  const stoneDark = mat(C.stoneDark, 0.95);
  const lacquer = lacquerMat(C.lacquer);
  const roof = mat(C.roof, 0.7);
  const gold = goldMat();
  const wood = mat(C.wood, 0.85);

  // Terrace
  box(root, [span * 1.45, 2.2, span * 1.15], [0, -1.1, 0], stoneDark);
  box(root, [span * 1.2, 2.0, span * 0.95], [0, 1.0, 0], stone);
  for (let i = 0; i < 5; i++) {
    box(root, [span * 0.5, 0.8, 1.6], [0, -0.4 + i * 0.8, span * 0.5 + 3 - i * 1.4], stone);
  }

  // Hall body
  const bodyW = span * 0.86;
  const bodyD = span * 0.62;
  const bodyH = 9;
  box(root, [bodyW, bodyH, bodyD], [0, 2 + bodyH / 2, 0], wood);
  box(root, [bodyW - 1.6, bodyH - 1.4, bodyD + 0.5], [0, 2 + bodyH / 2 + 0.3, 0], lacquer);

  // Pillars
  for (let i = 0; i < 6; i++) {
    const x = -bodyW / 2 + 2 + (bodyW - 4) * (i / 5);
    cylinder(root, 0.62, 0.62, bodyH + 1.6, [x, 2 + (bodyH + 1.6) / 2, bodyD / 2 + 1.4], lacquer);
    box(root, [1.7, 0.45, 1.7], [x, 2 + bodyH + 1.7, bodyD / 2 + 1.4], gold);
  }

  // Roofs
  let y = 2 + bodyH + 1.4;
  let r = Math.max(bodyW, bodyD) * 0.8;
  for (let t = 0; t < tiers; t++) {
    const rh = 7.5 - t * 1.8;
    pyramid(root, r, rh, [0, y + rh / 2, 0], roof);
    box(root, [0.5, 0.4, r * 1.2], [0, y + rh + 0.15, 0], gold);
    for (let c = 0; c < 4; c++) {
      const ang = (Math.PI * 2 * c) / 4 + Math.PI / 4;
      eave(root, [Math.cos(ang) * r * 0.72, y + 0.5, Math.sin(ang) * r * 0.72],
        r * 0.42, roof, -12, THREE.MathUtils.radToDeg(ang));
    }
    y += rh * 0.62;
    r *= 0.72;
  }

  // Lanterns under the first eave
  for (let i = 0; i < 5; i++) {
    const lx = -bodyW * 0.42 + bodyW * 0.84 * (i / 4);
    lantern(root, [lx, 2 + bodyH + 0.2, bodyD / 2 + 2.6], 0xf7b95a, 1.4);
  }
  return root;
}

export function buildPavilion(span = 13, bodyColor = C.lacquer) {
  const root = new THREE.Group();
  const stone = mat(C.stoneDark, 0.95);
  const wall = mat(bodyColor, 0.6);
  const roof = mat(C.roof, 0.72);
  const gold = mat(C.gold, 0.35, 0.8);

  box(root, [span * 1.25, 1.4, span * 1.25], [0, -0.7, 0], stone);
  box(root, [span * 0.8, 0.9, span * 0.8], [0, 1.15, 0], wall);
  for (let c = 0; c < 4; c++) {
    const ang = (Math.PI * 2 * c) / 4 + Math.PI / 4;
    cylinder(root, 0.34, 0.34, 6.4,
      [Math.cos(ang) * span * 0.42, 4.7, Math.sin(ang) * span * 0.42], wall, 10);
  }
  const rh = span * 0.55;
  pyramid(root, span * 0.82, rh, [0, 8 + rh / 2, 0], roof);
  box(root, [0.4, 0.35, span * 0.9], [0, 8 + rh + 0.2, 0], gold);
  for (let c = 0; c < 4; c++) {
    const ang = (Math.PI * 2 * c) / 4 + Math.PI / 4;
    eave(root, [Math.cos(ang) * span * 0.55, 8.3, Math.sin(ang) * span * 0.55],
      span * 0.38, roof, -10, THREE.MathUtils.radToDeg(ang));
  }
  return root;
}

// ---------------------------------------------------------------------------
// Vault
// ---------------------------------------------------------------------------

export function buildVault(width = 18) {
  const root = new THREE.Group();
  const stone = mat(0x2a2a2e, 0.95);
  const shelf = mat(0x382618, 0.9);
  const gold = mat(C.gold, 0.35, 0.8);
  const h = 9;
  const w = width;

  box(root, [w, 0.6, w], [0, -0.3, 0], stone);
  box(root, [w, 0.6, w], [0, h, 0], stone);
  box(root, [w, h, 0.6], [0, h / 2, -w / 2], stone);
  box(root, [w, h, 0.6], [0, h / 2, w / 2], stone);
  box(root, [0.6, h, w], [-w / 2, h / 2, 0], stone);
  box(root, [0.6, h, w], [w / 2, h / 2, 0], stone);

  for (const side of [-1, 1]) {
    const x = side * (w / 2 - 1.6);
    for (let level = 0; level < 4; level++) {
      const yy = 1.6 + level * 1.7;
      box(root, [2.4, 0.24, w * 0.82], [x, yy, 0], shelf);
      for (let i = 0; i < 7; i++) {
        const z = -w * 0.34 + (w * 0.68 * i) / 6;
        const tint = (i + level) % 3 ? 0x73d9ff : 0xd98cff;
        sphere(root, 0.26, [x + side * 0.5, yy + 0.5, z], glowMat(tint, 2.6), 8);
      }
      box(root, [2.5, 0.06, w * 0.82], [x, yy + 0.14, 0], gold);
    }
  }

  // Central table with elixir jars
  box(root, [4, 0.3, 2], [0, 1.2, 0], shelf);
  for (let i = 0; i < 5; i++) {
    cylinder(root, 0.3, 0.3, 0.75, [-1.5 + (3 * i) / 4, 1.75, 0], glowMat(0x99f2b3, 1.2), 10);
  }

  const light = new THREE.PointLight(0x8cc8ff, 60, w * 1.6, 2);
  light.position.set(0, h - 1.4, 0);
  root.add(light);
  return root;
}

// ---------------------------------------------------------------------------
// The rift
// ---------------------------------------------------------------------------

export function buildRift(radius = 96) {
  const root = new THREE.Group();
  root.name = 'Rift';

  const torus = new THREE.Mesh(
    new THREE.TorusGeometry(radius * 0.93, radius * 0.07, 16, 64),
    glowMat(0xffd166, 6),
  );
  root.add(torus);

  // Inner swirl: a custom shader, animated in the render loop.
  const swirlMat = new THREE.ShaderMaterial({
    transparent: true,
    depthWrite: false,
    blending: THREE.AdditiveBlending,
    side: THREE.DoubleSide,
    uniforms: {
      uTime: { value: 0 },
      uGold: { value: new THREE.Color(1.0, 0.84, 0.45) },
      uViolet: { value: new THREE.Color(0.55, 0.32, 0.95) },
    },
    vertexShader: `
      varying vec2 vUv;
      void main() {
        vUv = uv;
        gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0);
      }
    `,
    fragmentShader: `
      uniform float uTime;
      uniform vec3 uGold;
      uniform vec3 uViolet;
      varying vec2 vUv;
      void main() {
        vec2 p = vUv * 2.0 - 1.0;
        float r = length(p);
        if (r > 1.0) discard;
        float a = atan(p.y, p.x);
        float swirl = sin(a * 3.0 + r * 9.0 - uTime * 3.2) * 0.5 + 0.5;
        float core = 1.0 - smoothstep(0.0, 1.0, r);
        float ring = smoothstep(0.55, 0.92, r) * (1.0 - smoothstep(0.92, 1.0, r));
        vec3 col = mix(uViolet, uGold, core * 0.85 + swirl * 0.25);
        float alpha = (core * 0.9 + ring * 0.95) * (0.5 + swirl * 0.5);
        gl_FragColor = vec4(col * (1.4 + swirl * 0.9), alpha);
      }
    `,
  });
  const disc = new THREE.Mesh(new THREE.PlaneGeometry(radius * 1.72, radius * 1.72), swirlMat);
  root.add(disc);

  const light = new THREE.PointLight(0xffcc66, 900, radius * 12, 2);
  root.add(light);

  root.userData.swirlMat = swirlMat;
  return root;
}

// ---------------------------------------------------------------------------
// Fire
// ---------------------------------------------------------------------------

let emberTexture = null;
function ember() {
  if (emberTexture) return emberTexture;
  const s = 64;
  const canvas = document.createElement('canvas');
  canvas.width = canvas.height = s;
  const ctx = canvas.getContext('2d');
  const g = ctx.createRadialGradient(s / 2, s / 2, 0, s / 2, s / 2, s / 2);
  g.addColorStop(0, 'rgba(255,255,255,1)');
  g.addColorStop(0.45, 'rgba(255,200,120,0.65)');
  g.addColorStop(1, 'rgba(255,120,40,0)');
  ctx.fillStyle = g;
  ctx.fillRect(0, 0, s, s);
  emberTexture = new THREE.CanvasTexture(canvas);
  return emberTexture;
}

export function buildFire(intensity = 1) {
  const root = new THREE.Group();
  const count = Math.round(60 * intensity) + 20;
  const geo = new THREE.BufferGeometry();
  const pos = new Float32Array(count * 3);
  const life = new Float32Array(count);
  for (let i = 0; i < count; i++) {
    pos[i * 3] = (Math.random() - 0.5) * 5 * intensity;
    pos[i * 3 + 1] = Math.random() * 3;
    pos[i * 3 + 2] = (Math.random() - 0.5) * 5 * intensity;
    life[i] = Math.random();
  }
  geo.setAttribute('position', new THREE.BufferAttribute(pos, 3));
  const points = new THREE.Points(geo, new THREE.PointsMaterial({
    size: 7 * intensity,
    map: ember(),
    transparent: true,
    depthWrite: false,
    blending: THREE.AdditiveBlending,
    color: 0xff8a2a,
    sizeAttenuation: true,
  }));
  root.add(points);

  const light = new THREE.PointLight(0xff8833, 120 * intensity, 60 * intensity, 2);
  light.position.set(0, 3, 0);
  root.add(light);

  root.userData.life = life;
  root.userData.points = points;
  root.userData.intensity = intensity;
  return root;
}

export function tickFire(fire, dt, t) {
  const pts = fire.userData.points;
  const life = fire.userData.life;
  const intensity = fire.userData.intensity;
  const arr = pts.geometry.attributes.position.array;
  for (let i = 0; i < life.length; i++) {
    life[i] += dt * (0.8 + (i % 5) * 0.1);
    if (life[i] > 1) {
      life[i] = 0;
      arr[i * 3] = (Math.random() - 0.5) * 5 * intensity;
      arr[i * 3 + 2] = (Math.random() - 0.5) * 5 * intensity;
      arr[i * 3 + 1] = 0;
    }
    arr[i * 3 + 1] = life[i] * (9 + (i % 3) * 3) * intensity;
    // Sway as it rises.
    arr[i * 3] += Math.sin(t * 3 + i) * dt * 0.6;
  }
  pts.geometry.attributes.position.needsUpdate = true;
}

// ---------------------------------------------------------------------------
// Characters
// ---------------------------------------------------------------------------

export function buildCultivator({
  robe = 0x2c3555,
  accent = 0xd4a94f,
  goldEyes = false,
  child = false,
  weapon = true,
} = {}) {
  const root = new THREE.Group();
  const s = child ? 0.62 : 1;
  const robeMat = mat(robe, 0.78);
  const skin = mat(C.skin, 0.72);
  const hair = mat(C.hair, 0.55);
  const trim = mat(accent, 0.35, 0.7);

  // Robe, torso, sash, collar
  cylinder(root, 0.2 * s, 0.34 * s, 1.25 * s, [0, 0.62 * s, 0], robeMat, 14);
  box(root, [0.46 * s, 0.62 * s, 0.28 * s], [0, 1.42 * s, 0], robeMat);
  box(root, [0.5 * s, 0.1 * s, 0.31 * s], [0, 1.14 * s, 0], trim);
  box(root, [0.62 * s, 0.14 * s, 0.3 * s], [0, 1.7 * s, 0], trim);

  // Head and hair
  sphere(root, 0.155 * s, [0, 1.9 * s, 0], skin, 16);
  sphere(root, 0.165 * s, [0, 1.95 * s, -0.02 * s], hair, 16);
  box(root, [0.22 * s, 0.62 * s, 0.1 * s], [0, 1.62 * s, -0.13 * s], hair);
  cylinder(root, 0.02 * s, 0.055 * s, 0.16 * s, [0, 2.14 * s, 0], hair, 8);

  // Eyes
  const eyeCol = goldEyes ? 0xffd24a : 0x141218;
  for (const side of [-1, 1]) {
    sphere(root, 0.03 * s, [side * 0.058 * s, 1.91 * s, 0.132 * s],
      glowMat(eyeCol, goldEyes ? 9 : 0.001), 8);
  }
  if (goldEyes) {
    const halo = new THREE.PointLight(0xffd24a, 40, 24, 2);
    halo.position.set(0, 1.95 * s, 0.3 * s);
    root.add(halo);
  }

  // Arms
  for (const side of [-1, 1]) {
    const arm = cylinder(root, 0.075 * s, 0.075 * s, 0.78 * s, [side * 0.3 * s, 1.42 * s, 0.02 * s], robeMat, 8);
    arm.rotation.z = side * THREE.MathUtils.degToRad(6);
  }

  if (weapon) {
    box(root, [0.05 * s, 0.05 * s, 1.15 * s], [0.34 * s, 1.05 * s, -0.35 * s],
      mat(0xdbe6f5, 0.12, 1));
    box(root, [0.2 * s, 0.05 * s, 0.06 * s], [0.34 * s, 1.05 * s, 0.22 * s], trim);
  }
  root.name = 'Cultivator';
  return root;
}

export function buildAssassin() {
  const root = buildCultivator({ robe: 0x121216, accent: 0x3a0d10, weapon: true });
  root.name = 'Assassin';
  sphere(root, 0.19, [0, 1.93, -0.03], mat(0x0d0d11, 0.6), 12);
  box(root, [0.2, 0.035, 0.04], [0, 1.87, 0.14], mat(0x8c1010, 0.4));
  return root;
}

// ---------------------------------------------------------------------------
// Shockwave
// ---------------------------------------------------------------------------

export function buildShockwave() {
  const mesh = new THREE.Mesh(
    new THREE.TorusGeometry(1, 0.08, 12, 64),
    glowMat(0xffd76a, 9),
  );
  mesh.name = 'Shockwave';
  mesh.rotation.x = Math.PI / 2;
  mesh.scale.setScalar(0.1);
  mesh.visible = false;
  return mesh;
}

// ---------------------------------------------------------------------------
// Pillar of light
// ---------------------------------------------------------------------------

export function buildPillar() {
  const geo = new THREE.CylinderGeometry(9, 15, 420, 24, 1, true);
  const matLight = new THREE.ShaderMaterial({
    transparent: true,
    depthWrite: false,
    blending: THREE.AdditiveBlending,
    side: THREE.DoubleSide,
    uniforms: { uTime: { value: 0 }, uStrength: { value: 1 } },
    vertexShader: `
      varying float vH;
      varying vec3 vNormalV;
      varying vec3 vView;
      void main() {
        vH = uv.y;
        vec4 mv = modelViewMatrix * vec4(position, 1.0);
        vNormalV = normalize(normalMatrix * normal);
        vView = normalize(-mv.xyz);
        gl_Position = projectionMatrix * mv;
      }
    `,
    fragmentShader: `
      uniform float uTime;
      uniform float uStrength;
      varying float vH;
      varying vec3 vNormalV;
      varying vec3 vView;
      void main() {
        float fall = pow(1.0 - vH, 1.6);
        float edge = pow(clamp(1.0 - abs(dot(vNormalV, vView)), 0.0, 1.0), 0.6);
        float band = 0.85 + 0.15 * sin(vH * 26.0 - uTime * 2.2);
        vec3 col = vec3(1.0, 0.88, 0.58) * (1.5 + fall * 2.2) * band;
        gl_FragColor = vec4(col, clamp(fall * edge * uStrength, 0.0, 1.0) * 0.85);
      }
    `,
  });
  const mesh = new THREE.Mesh(geo, matLight);
  mesh.position.y = 200;
  mesh.userData.material = matLight;
  return mesh;
}

// ---------------------------------------------------------------------------
// Sky
// ---------------------------------------------------------------------------

export function buildSky() {
  const geo = new THREE.SphereGeometry(4000, 32, 24);
  const matSky = new THREE.ShaderMaterial({
    side: THREE.BackSide,
    depthWrite: false,
    uniforms: {
      uTop: { value: new THREE.Color(0x16233d) },
      uHorizon: { value: new THREE.Color(0xcfdae4) },
      uBottom: { value: new THREE.Color(0x0d131b) },
      uSunDir: { value: new THREE.Vector3(0.4, 0.6, 0.3).normalize() },
      uSunColor: { value: new THREE.Color(0xffe7c4) },
    },
    vertexShader: `
      varying vec3 vDir;
      void main() {
        vDir = normalize(position);
        gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0);
      }
    `,
    fragmentShader: `
      uniform vec3 uTop;
      uniform vec3 uHorizon;
      uniform vec3 uBottom;
      uniform vec3 uSunDir;
      uniform vec3 uSunColor;
      varying vec3 vDir;
      void main() {
        float h = vDir.y;
        vec3 col = h > 0.0
          ? mix(uHorizon, uTop, pow(clamp(h, 0.0, 1.0), 0.55))
          : mix(uHorizon, uBottom, pow(clamp(-h, 0.0, 1.0), 0.5));
        float sun = pow(max(dot(normalize(vDir), normalize(uSunDir)), 0.0), 380.0);
        float halo = pow(max(dot(normalize(vDir), normalize(uSunDir)), 0.0), 12.0) * 0.25;
        col += uSunColor * (sun * 3.0 + halo);
        gl_FragColor = vec4(col, 1.0);
      }
    `,
  });
  return new THREE.Mesh(geo, matSky);
}
