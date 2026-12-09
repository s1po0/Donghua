// Story - the director, ported from scripts/story.gd.
//
// Six shots for episode 1, each with its own set, camera move, time of day,
// weather and effects. The camera interpolates between two keyframes with a
// smooth ease and pushes its FOV in across every shot.

import * as THREE from './vendor/three.module.js';
import * as SCENE from './scene.js';

export const SHOTS = [
  {
    id: 1,
    title: 'لە جیهانێکی ترەوە',
    subtitle: 'Transmigration',
    time: '00:00 – 01:30',
    site: 'rift',
    duration: 12,
    from: { pos: [240, -140, 330], look: [0, 40, 0] },
    to: { pos: [70, -60, 140], look: [0, 60, 0] },
    hour: 23.5,
    weather: 'storm',
    shake: 0.34,
  },
  {
    id: 2,
    title: 'لەدایکبوون لە کۆشکی لین',
    subtitle: 'Rebirth in the Lin Clan Palace',
    time: '01:30 – 03:30',
    site: 'palace',
    duration: 14,
    from: { pos: [170, 135, 215], look: [0, 34, 0] },
    to: { pos: [46, 30, 84], look: [0, 24, 6] },
    hour: 7.2,
    weather: 'mist',
    shake: 0,
  },
  {
    id: 3,
    title: 'سامانی کلان و نهێنییەکان',
    subtitle: 'Clan wealth & hidden secrets',
    time: '03:30 – 05:30',
    site: 'vault',
    duration: 12,
    from: { pos: [-7.4, 7.4, 7.6], look: [0, 2.4, 0] },
    to: { pos: [-6.0, 5.2, 6.4], look: [0.6, 3.4, 0] },
    hour: 1.5,
    weather: 'clear',
    shake: 0,
  },
  {
    id: 4,
    title: 'پیلانی دوژمنان',
    subtitle: "The enemies' plot",
    time: '05:30 – 07:30',
    site: 'estate',
    duration: 12,
    from: { pos: [-66, 40, -72], look: [0, 10, 0] },
    to: { pos: [-32, 17, -36], look: [0, 12, 0] },
    hour: 22,
    weather: 'rain',
    shake: 0,
  },
  {
    id: 5,
    title: 'شەوی هێرش و ئاگر',
    subtitle: 'Night of the raid & fire',
    time: '07:30 – 10:00',
    site: 'estate',
    duration: 15,
    from: { pos: [-110, 72, -125], look: [0, 16, 0] },
    to: { pos: [80, 52, 110], look: [0, 20, 12] },
    hour: 0.8,
    weather: 'storm',
    shake: 0.55,
  },
  {
    id: 6,
    title: 'هەڵچوونی هێزی ڕاستەقینە',
    subtitle: 'Awakening of true power',
    time: '10:00 – 12:00',
    site: 'palace',
    duration: 13,
    from: { pos: [30, 14, 52], look: [0, 5, 24] },
    to: { pos: [7, 7, 38], look: [0, 5, 23] },
    hour: 1.2,
    weather: 'storm',
    shake: 0.15,
  },
];

// ---------------------------------------------------------------------------
// A shot's physical set. Everything is built once; visibility switches.
// ---------------------------------------------------------------------------

export class Stage {
  constructor(terrainInfo) {
    this.group = new THREE.Group();
    this.fires = [];
    this.assassins = [];
    this.info = terrainInfo;

    this.sites = {
      rift: new THREE.Group(),
      palace: new THREE.Group(),
      vault: new THREE.Group(),
      estate: new THREE.Group(),
    };
    for (const k of Object.keys(this.sites)) this.group.add(this.sites[k]);
    this.build();
  }

  build() {
    const half = this.info.half;
    this.palacePos = new THREE.Vector3(0, this.info.palaceY, 0);
    this.estatePos = new THREE.Vector3(half * 0.42, this.info.estateY, half * 0.38);
    this.riftPos = new THREE.Vector3(0, this.info.palaceY + 620, -half * 0.42);
    this.vaultPos = new THREE.Vector3(0, -1400, 0);

    // --- Rift ---
    const rift = SCENE.buildRift(96);
    rift.position.copy(this.riftPos);
    this.sites.rift.add(rift);
    this.riftSwirl = rift.userData.swirlMat;

    const storm = new THREE.Group();
    for (let i = 0; i < 16; i++) {
      const s = new THREE.Mesh(
        new THREE.SphereGeometry(120 + Math.random() * 160, 12, 8),
        new THREE.MeshStandardMaterial({
          color: 0x2c2f3c, roughness: 1, transparent: true, opacity: 0.55,
        }),
      );
      s.position.set(
        (Math.random() - 0.5) * 2200,
        -160 - Math.random() * 180,
        (Math.random() - 0.5) * 2200,
      );
      s.scale.y = 0.35;
      storm.add(s);
    }
    storm.position.copy(this.riftPos);
    this.sites.rift.add(storm);

    // --- Palace on the summit ---
    const palace = SCENE.buildPalace(70, 3);
    palace.position.copy(this.palacePos);
    this.sites.palace.add(palace);

    for (let i = 0; i < 4; i++) {
      const a = (Math.PI * 2 * i) / 4;
      const tower = SCENE.buildPavilion(15, 0x7a1712);
      tower.position.set(
        this.palacePos.x + Math.cos(a) * 108,
        this.palacePos.y,
        this.palacePos.z + Math.sin(a) * 108,
      );
      tower.rotation.y = a;
      this.sites.palace.add(tower);
    }
    for (let i = 0; i < 6; i++) {
      const a = (Math.PI * 2 * i) / 6;
      SCENE.lantern(this.sites.palace, [
        this.palacePos.x + Math.cos(a) * 52,
        this.palacePos.y + 3,
        this.palacePos.z + Math.sin(a) * 52,
      ], 0xffb85a, 1.2);
    }

    // Pillar of light
    this.pillar = SCENE.buildPillar();
    this.pillar.position.set(this.palacePos.x, this.palacePos.y, this.palacePos.z - 8);
    this.sites.palace.add(this.pillar);

    // --- Vault below the map ---
    const vault = SCENE.buildVault(18);
    vault.position.copy(this.vaultPos);
    this.sites.vault.add(vault);

    // --- Rival estate ---
    for (let i = 0; i < 5; i++) {
      const a = (Math.PI * 2 * i) / 5 + 0.6;
      const d = 40 + (i % 3) * 26;
      const pav = SCENE.buildPavilion(16, 0x2a1210);
      pav.position.set(
        this.estatePos.x + Math.cos(a) * d,
        this.estatePos.y,
        this.estatePos.z + Math.sin(a) * d,
      );
      pav.rotation.y = a * 1.7;
      this.sites.estate.add(pav);
    }
    for (let i = 0; i < 8; i++) {
      const a = (Math.PI * 2 * i) / 8;
      SCENE.lantern(this.sites.estate, [
        this.estatePos.x + Math.cos(a) * 60,
        this.estatePos.y + 4,
        this.estatePos.z + Math.sin(a) * 60,
      ], 0xdd4022, 0.9, 0.5);
    }

    // Fires on both estates, hidden until the raid.
    for (let i = 0; i < 7; i++) {
      const a = (Math.PI * 2 * i) / 7 + 0.35;
      const f = SCENE.buildFire(0.8 + (i % 3) * 0.35);
      f.position.set(
        this.estatePos.x + Math.cos(a) * (46 + (i % 4) * 18),
        this.estatePos.y + 1,
        this.estatePos.z + Math.sin(a) * (46 + (i % 3) * 20),
      );
      f.visible = false;
      this.sites.estate.add(f);
      this.fires.push(f);
    }
    for (let i = 0; i < 4; i++) {
      const a = (Math.PI * 2 * i) / 4 + 1.2;
      const f = SCENE.buildFire(1);
      f.position.set(
        this.palacePos.x + Math.cos(a) * 88,
        this.palacePos.y + 2,
        this.palacePos.z + Math.sin(a) * 88,
      );
      f.visible = false;
      this.sites.palace.add(f);
      this.fires.push(f);
    }

    // --- Cast ---
    this.sipanChild = SCENE.buildCultivator({ robe: 0x33405e, accent: 0xcaa955, child: true, weapon: false });
    this.sipanChild.position.set(this.palacePos.x, this.palacePos.y + 2.4, this.palacePos.z + 30);
    this.sipanChild.rotation.y = Math.PI;
    this.sites.palace.add(this.sipanChild);

    this.sipanAwakened = SCENE.buildCultivator({ robe: 0x28304f, accent: 0xe8bf5e, goldEyes: true });
    this.sipanAwakened.position.set(this.palacePos.x, this.palacePos.y + 2.4, this.palacePos.z + 26);
    this.sipanAwakened.rotation.y = Math.PI;
    this.sites.palace.add(this.sipanAwakened);

    this.mother = SCENE.buildCultivator({ robe: 0x6b2937, accent: 0xdbae63, weapon: false });
    this.mother.position.set(this.palacePos.x + 5, this.palacePos.y + 2.4, this.palacePos.z + 34);
    this.mother.rotation.y = Math.PI * 0.85;
    this.sites.palace.add(this.mother);

    this.father = SCENE.buildCultivator({ robe: 0x222c4a, accent: 0xe0b656 });
    this.father.position.set(this.palacePos.x - 70, this.palacePos.y + 96, this.palacePos.z - 92);
    this.father.rotation.y = Math.PI * 1.2;
    this.sites.palace.add(this.father);

    for (let i = 0; i < 10; i++) {
      const a = (Math.PI * 2 * i) / 10;
      const r = 30 + (i % 4) * 15;
      const asn = SCENE.buildAssassin();
      asn.position.set(
        this.estatePos.x + Math.cos(a) * r,
        this.estatePos.y + 0.6,
        this.estatePos.z + Math.sin(a) * r,
      );
      asn.rotation.y = -a;
      this.sites.estate.add(asn);
      this.assassins.push(asn);
    }

    this.shockwave = SCENE.buildShockwave();
    this.shockwave.position.copy(this.sipanAwakened.position).add(new THREE.Vector3(0, 1.2, 0));
    this.sites.palace.add(this.shockwave);

    // A serpent that circles the rift (shot 1).
    this.snake = null;

    this.hideAll();
  }

  // World-space origin of each location, so shot coordinates can stay local.
  originFor(site) {
    switch (site) {
      case 'rift': return this.riftPos;
      case 'palace': return this.palacePos;
      case 'estate': return this.estatePos;
      case 'vault': return this.vaultPos;
      default: return new THREE.Vector3();
    }
  }

  hideAll() {
    for (const k of Object.keys(this.sites)) this.sites[k].visible = false;
  }

  showOnly(which) {
    // A serpent that circles the rift (shot 1).
    this.snake = null;

    this.hideAll();
    if (this.sites[which]) this.sites[which].visible = true;
  }

  showCast({ child = false, awakened = false, mother = false, father = false }) {
    this.sipanChild.visible = child;
    this.sipanAwakened.visible = awakened;
    this.mother.visible = mother;
    this.father.visible = father;
  }

  setFires(on) {
    for (const f of this.fires) f.visible = on;
  }

  setAssassins(on) {
    for (const a of this.assassins) a.visible = on;
  }

  setPillar(on, strength = 1) {
    this.pillar.visible = on;
    this.pillar.userData.material.uniforms.uStrength.value = strength;
  }

  // Ambient motion, advanced each frame.
  tick(dt, t) {
    for (let i = 0; i < this.assassins.length; i++) {
      const a = this.assassins[i];
      if (!a.visible) continue;
      const phase = t * 0.55 + i * 1.3;
      a.position.y = this.estatePos.y + 8 + Math.sin(phase) * 6;
      a.rotation.z = Math.sin(phase * 0.7) * 0.22;
      a.rotation.y += dt * 0.35;
    }
    for (const c of [this.sipanChild, this.sipanAwakened, this.mother]) {
      if (c.visible) c.rotation.z = Math.sin(t * 0.9 + c.position.x) * 0.012;
    }
    if (this.father.visible) {
      this.father.position.y = this.palacePos.y + 96 + Math.sin(t * 0.8) * 3;
    }
    if (this.shockwave.visible) {
      const s = Math.min(this.shockwave.scale.x + dt * 50, 140);
      this.shockwave.scale.set(s, s * 0.35, s);
      this.shockwave.material.emissiveIntensity = 9 * Math.max(0, 1 - s / 140);
    }
    for (const f of this.fires) {
      if (f.visible) SCENE.tickFire(f, dt, t);
    }
    if (this.riftSwirl) this.riftSwirl.uniforms.uTime.value = t;
    if (this.pillar.visible) this.pillar.rotation.y += dt * 0.25;
  }
}

// ---------------------------------------------------------------------------
// Director
// ---------------------------------------------------------------------------

export class Director {
  constructor({ stage, camera, onShot, onTime }) {
    this.stage = stage;
    this.camera = camera;
    this.onShot = onShot;
    this.onTime = onTime;
    this.index = 0;
    this.t = 0;
    this.playing = false;
    this.looping = true;
    this.speed = 1;
    this.shakeAmount = 0;
    this.appliedShock = false;
  }

  play(from = 0) {
    this.playing = true;
    this.goto(from);
  }

  stop() {
    this.playing = false;
  }

  goto(index) {
    this.index = Math.max(0, Math.min(index, SHOTS.length - 1));
    this.t = 0;
    this.appliedShock = false;
    const s = SHOTS[this.index];
    this.stage.showOnly(s.site);
    this.stage.setFires(this.index >= 4);
    this.stage.setAssassins(this.index >= 3);
    this.stage.setPillar(this.index === 1 || this.index === 2, this.index === 1 ? 1 : 0.35);
    this.stage.shockwave.visible = false;
    this.stage.shockwave.scale.setScalar(0.1);

    if (this.index === 0) this.stage.showCast({});
    else if (this.index === 1) this.stage.showCast({ child: true, mother: true });
    else if (this.index === 2) this.stage.showCast({});
    else if (this.index === 3) this.stage.showCast({});
    else if (this.index === 4) this.stage.showCast({ mother: true });
    else this.stage.showCast({ awakened: true, mother: true, father: true });

    if (this.index === 1) {
      this.stage.sipanChild.scale.setScalar(0.45);
    } else if (this.stage.sipanChild) {
      this.stage.sipanChild.scale.setScalar(1);
    }

    this.shakeAmount = s.shake;
    if (this.onShot) this.onShot(s, this.index);
  }

  update(dt, elapsed) {
    if (!this.playing) {
      this.stage.tick(dt, elapsed);
      return;
    }
    const s = SHOTS[this.index];
    this.t += dt * this.speed;
    const k = Math.min(this.t / s.duration, 1);
    const e = k * k * (3 - 2 * k);

    // Camera: lerp between the shot's two keyframes.
    const px = s.from.pos[0] + (s.to.pos[0] - s.from.pos[0]) * e;
    const py = s.from.pos[1] + (s.to.pos[1] - s.from.pos[1]) * e;
    const pz = s.from.pos[2] + (s.to.pos[2] - s.from.pos[2]) * e;
    const lx = s.from.look[0] + (s.to.look[0] - s.from.look[0]) * e;
    const ly = s.from.look[1] + (s.to.look[1] - s.from.look[1]) * e;
    const lz = s.from.look[2] + (s.to.look[2] - s.from.look[2]) * e;

    // Shot coordinates are local to the location they belong to.
    const origin = this.stage.originFor(s.site);
    this.camera.position.set(px + origin.x, py + origin.y, pz + origin.z);
    this.camera.lookAt(lx + origin.x, ly + origin.y, lz + origin.z);

    // Shake, decaying over the shot.
    if (this.shakeAmount > 0.002) {
      const amp = this.shakeAmount * (1 - e * 0.85);
      this.camera.position.x += (Math.random() - 0.5) * amp * 6;
      this.camera.position.y += (Math.random() - 0.5) * amp * 6;
      this.camera.position.z += (Math.random() - 0.5) * amp * 6;
    }

    // Push-in.
    this.camera.fov = 58 - 12 * e;
    this.camera.updateProjectionMatrix();

    // The shockwave lands a beat into the finale.
    if (this.index === 5 && !this.appliedShock && this.t > 1.6) {
      this.appliedShock = true;
      this.stage.shockwave.visible = true;
    }

    this.stage.tick(dt, elapsed);
    if (this.onTime) this.onTime(k, s);

    if (this.t >= s.duration) {
      if (this.index + 1 < SHOTS.length) this.goto(this.index + 1);
      else if (this.looping) this.goto(0);
      else this.playing = false;
    }
  }
}
