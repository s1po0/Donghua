// Donghua - episode 1 in the browser.
//
// Generates the same island as the Godot build (same noise, same formula),
// builds the six sets, and plays the episode with a cinematic camera.

import * as THREE from './vendor/three.module.js';
import { buildHeights, heightAt, PARAMS } from './world.js';
import * as SCENE from './scene.js';
import * as ENV from './environment.js';
import { createPipeline } from './render.js';
import { Stage, Director, SHOTS } from './story.js';
import { buildSnake } from './snake.js';

const SIZE = 1536;   // world pixels (1 m each) - a 1.5 km island
const STEP = 2;      // metres between terrain vertices

const els = {
  loading: document.getElementById('loading'),
  bar: document.getElementById('bar'),
  step: document.getElementById('step'),
  hud: document.getElementById('hud'),
  shotNum: document.getElementById('shot-num'),
  shotTitle: document.getElementById('shot-title'),
  shotSub: document.getElementById('shot-sub'),
  time: document.getElementById('shot-time'),
  progress: document.getElementById('shot-progress-fill'),
  buttons: document.getElementById('shot-buttons'),
  play: document.getElementById('play'),
  speed: document.getElementById('speed'),
  orbit: document.getElementById('orbit'),
};

const state = {
  playing: true,
  speed: 1,
  orbit: false,
};

// ---------------------------------------------------------------------------
// Renderer / scene
// ---------------------------------------------------------------------------

const renderer = new THREE.WebGLRenderer({ antialias: false, powerPreference: 'high-performance' });
renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
renderer.setSize(window.innerWidth, window.innerHeight);
renderer.shadowMap.enabled = true;
renderer.shadowMap.type = THREE.PCFSoftShadowMap;
renderer.toneMapping = THREE.ACESFilmicToneMapping;
renderer.toneMappingExposure = 1.0;
renderer.outputColorSpace = THREE.SRGBColorSpace;
document.getElementById('canvas-wrap').appendChild(renderer.domElement);

const scene = new THREE.Scene();
const camera = new THREE.PerspectiveCamera(55, window.innerWidth / window.innerHeight, 0.1, 12000);

// Sky + fog
const sky = SCENE.buildSky();
scene.add(sky);

// Reflect the sky into metallic surfaces (gold ornaments, water highlights).
const pmrem = new THREE.PMREMGenerator(renderer);
pmrem.compileEquirectangularShader();
const envScene = new THREE.Scene();
envScene.add(SCENE.buildSky());
const envRT = pmrem.fromScene(envScene, 0.04);
scene.fog = new THREE.FogExp2(0xbccbd8, 0.00022);

// Sun
const sun = new THREE.DirectionalLight(0xfff2dd, 2.2);
sun.castShadow = true;
sun.shadow.mapSize.set(2048, 2048);
sun.shadow.camera.near = 10;
sun.shadow.camera.far = 3000;
const sc = 900;
sun.shadow.camera.left = -sc;
sun.shadow.camera.right = sc;
sun.shadow.camera.top = sc;
sun.shadow.camera.bottom = -sc;
sun.shadow.bias = -0.0012;
scene.add(sun);

const ambient = new THREE.HemisphereLight(0xbcd4e8, 0x2a2c24, 1.1);
scene.add(ambient);

// ---------------------------------------------------------------------------
// Loading
// ---------------------------------------------------------------------------

function setProgress(step, fraction) {
  els.step.textContent = step;
  els.bar.style.width = `${Math.round(fraction * 100)}%`;
}

const nextFrame = () => new Promise((r) => requestAnimationFrame(() => r()));

async function boot() {
  setProgress('شێوەکردنی دوورگە · Raising the massif', 0.05);
  await nextFrame();

  const world = buildHeights(SIZE, (f) => setProgress('شێوەکردنی دوورگە · Raising the massif', 0.05 + f * 0.5));
  await nextFrame();

  setProgress('دروستکردنی مێش · Building the mesh', 0.6);
  await nextFrame();
  const terrain = SCENE.buildTerrain(world, STEP);
  scene.add(terrain);

  const water = SCENE.buildWater(SIZE * 1.9);
  scene.add(water);

  setProgress('ڕوەک و بەرد · Foliage & rock', 0.68);
  await nextFrame();
  const foliage = ENV.scatterFoliage(world, { half: SIZE * 0.5, peak: PARAMS.peakHeight });
  scene.add(foliage);
  const rocks = ENV.scatterRocks(world, { half: SIZE * 0.5, count: 320 });
  scene.add(rocks);
  const clouds = ENV.buildClouds();
  scene.add(clouds);
  const birds = ENV.buildBirds();
  scene.add(birds);

  setProgress('ڕازاندنەوە · Dressing the sets', 0.82);
  await nextFrame();

  // Height info for the sets: pick a summit plateau for the palace.
  const half = SIZE * 0.5;
  let palaceY = 200;
  let bestScore = Infinity;
  const want = PARAMS.peakHeight * 0.55;
  for (let i = 0; i < 96; i++) {
    const a = (Math.PI * 2 * i) / 96;
    const r = 70 + (i % 9) * 40;
    const x = Math.cos(a) * r;
    const z = Math.sin(a) * r;
    const h = heightAt(world, x, z);
    const score = Math.abs(h - want);
    if (score < bestScore) {
      bestScore = score;
      palaceY = h;
    }
  }

  const stage = new Stage({
    half,
    palaceY: palaceY - 2,
    estateY: heightAt(world, half * 0.42, half * 0.38) - 1,
  });
  scene.add(stage.group);

  // The spirit beast: a 3D serpent that circles the rift.
  const snake = buildSnake({ radius: 2.6, length: 130 });
  snake.position.copy(stage.riftPos).add(new THREE.Vector3(0, -120, 0));
  stage.sites.rift.add(snake);

  setProgress('کامێرا · Camera', 0.94);
  await nextFrame();

  buildShotButtons(stage);
  const director = new Director({
    stage,
    camera,
    onShot: (shot, i) => showShot(shot, i),
    onTime: (k) => { els.progress.style.width = `${Math.round(k * 100)}%`; },
  });
  director.play(0);

  // Controls
  window.__directorGoto = (i) => {
    state.orbit = false;
    state.playing = true;
    director.play(i);
  };
  els.play.textContent = '⏸';

  els.play.addEventListener('click', () => {
    state.playing = !state.playing;
    els.play.textContent = state.playing ? '⏸' : '▶';
  });
  els.speed.addEventListener('change', () => {
    state.speed = parseFloat(els.speed.value);
  });
  els.orbit.addEventListener('click', () => {
    state.orbit = !state.orbit;
    els.orbit.classList.toggle('active', state.orbit);
  });
  window.addEventListener('keydown', (e) => {
    if (e.key >= '1' && e.key <= '6') window.__directorGoto(parseInt(e.key, 10) - 1);
    if (e.key === ' ') { els.play.click(); e.preventDefault(); }
    if (e.key.toLowerCase() === 'c') els.orbit.click();
  });

  scene.environment = envRT.texture;
  scene.environmentIntensity = 0.45;

  const pipeline = createPipeline(renderer, scene, camera);
  pipelineRef = pipeline;

  document.body.classList.add('cinema');
  els.loading.classList.add('done');
  els.hud.classList.add('ready');

  // -------------------------------------------------------------------------
  // Loop
  // -------------------------------------------------------------------------

  const clock = new THREE.Clock();
  let elapsed = 0;
  let orbitTarget = new THREE.Vector3(0, palaceY * 0.4, 0);
  let orbitAngle = 0;

  let frames = 0;
  let fpsTimer = 0;
  let fps = 60;
  const fpsEl = document.getElementById('fps');

  function loop() {
    requestAnimationFrame(loop);
    const dt = Math.min(clock.getDelta(), 0.05);
    elapsed += dt;

    // Rolling FPS readout (cheap: one update every half second).
    frames++;
    fpsTimer += dt;
    if (fpsTimer >= 0.5) {
      fps = Math.round(frames / fpsTimer);
      frames = 0;
      fpsTimer = 0;
      if (fpsEl) fpsEl.textContent = `${fps} fps`;
    }

    if (state.orbit) {
      orbitAngle += dt * 0.08;
      const radius = half * 0.85;
      camera.position.set(
        Math.cos(orbitAngle) * radius,
        palaceY + 220 + Math.sin(orbitAngle * 2) * 40,
        Math.sin(orbitAngle) * radius,
      );
      camera.lookAt(orbitTarget);
      stage.tick(dt, elapsed);
      for (const f of stage.fires) f.visible = false;
    } else {
      director.speed = state.speed;
      director.playing = state.playing;
      director.update(dt, elapsed);
    }

    // Sun follows the current shot's hour.
    const hour = SHOTS[director.index]?.hour ?? 9;
    updateSun(hour);
    if (water.userData.material) {
      water.userData.material.uniforms.uSunDir.value.copy(sun.position).normalize();
      water.userData.material.uniforms.uSky.value.setHSL(0.57, 0.22, 0.35 + ambient.intensity * 0.18);
    }

    // Living set: wind on foliage, clouds drifting, birds circling, snake.
    ENV.tickWind(foliage.userData.windMaterials, elapsed);
    if (water.userData.material) water.userData.material.uniforms.uTime.value = elapsed;
    clouds.userData.tick(dt, elapsed);
    birds.userData.tick(dt, elapsed);
    snake.userData.update(elapsed);

    pipeline.render(dt, elapsed);
  }

  function updateSun(hour) {
    const t = (hour - 6) / 12;
    const elevation = Math.sin(Math.min(Math.max(t, 0), 1) * Math.PI) * 62;
    const azimuth = 95 + 170 * Math.min(Math.max(t, 0), 1);
    const el = Math.max(elevation, 1) * (Math.PI / 180);
    const az = azimuth * (Math.PI / 180);
    sun.position.set(
      Math.cos(az) * Math.cos(el) * 1800,
      Math.sin(el) * 1800,
      Math.sin(az) * Math.cos(el) * 1800,
    );
    const noon = Math.min(Math.max(elevation / 55, 0), 1);
    sun.intensity = 0.15 + noon * 2.2;
    sun.color.setHSL(0.08 + noon * 0.04, 0.55 - noon * 0.35, 0.55 + noon * 0.35);
    ambient.intensity = 0.25 + noon * 0.9;
    sky.material.uniforms.uSunDir.value.copy(sun.position).normalize();
    scene.fog.color.setRGB(
      0.62 + noon * 0.18,
      0.68 + noon * 0.16,
      0.72 + noon * 0.14,
    );
  }

  loop();
}

// ---------------------------------------------------------------------------
// UI
// ---------------------------------------------------------------------------

function showShot(shot, index) {
  els.shotNum.textContent = String(index + 1).padStart(2, '0');
  // Restart the title animation for each cut.
  els.shotTitle.style.animation = 'none';
  void els.shotTitle.offsetWidth;
  els.shotTitle.style.animation = '';
  els.shotTitle.textContent = shot.title;
  els.shotSub.textContent = shot.subtitle;
  els.time.textContent = shot.time;
  for (const btn of els.buttons.children) {
    btn.classList.toggle('active', Number(btn.dataset.index) === index);
  }
}

function buildShotButtons(stage) {
  els.buttons.innerHTML = '';
  SHOTS.forEach((shot, i) => {
    const b = document.createElement('button');
    b.textContent = String(i + 1);
    b.dataset.index = String(i);
    b.title = shot.subtitle;
    b.addEventListener('click', () => {
      window.__directorGoto(i);
    });
    els.buttons.appendChild(b);
  });
}

let pipelineRef = null;
window.addEventListener('resize', () => {
  camera.aspect = window.innerWidth / window.innerHeight;
  camera.updateProjectionMatrix();
  renderer.setSize(window.innerWidth, window.innerHeight);
  if (pipelineRef) pipelineRef.setSize(window.innerWidth, window.innerHeight);
});

boot().catch((err) => {
  console.error(err);
  els.step.textContent = 'هەڵە · Error: ' + err.message;
});

export { state };
