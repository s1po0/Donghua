// World generation - a faithful JavaScript port of scripts/noise_field.gd and
// the terrain formula in scripts/world_generator.gd, so the web build shows the
// same island as the Godot build.
//
// Keep this file in sync with tools/preview.py and the two GDScript originals.

export const SEA_LEVEL = 0;
export const FLOOR_HEIGHT = -26;
export const LAND_PERCENTILE = 21;
export const PEAK_PERCENTILE = 99.5;

export class NoiseField {
  constructor(seed = 1337) {
    this.seed = seed | 0;
  }

  // 32-bit integer hash of a lattice point (+ salt). Mirrors _hash() in GDScript.
  hash(x, y, salt) {
    let h = Math.imul(x | 0, 374761393) + Math.imul(y | 0, 668265263) + Math.imul(salt | 0, 1274126177);
    h = h | 0;
    h = (h ^ (h >>> 13)) | 0;
    h = Math.imul(h, 1274126177) | 0;
    h = (h ^ (h >>> 16)) | 0;
    return h & 0xffff;
  }

  grad(x, y, salt) {
    const angle = this.hash(x, y, salt + this.seed) * (Math.PI * 2 / 65536);
    return [Math.cos(angle), Math.sin(angle)];
  }

  static fade(t) {
    return t * t * t * (t * (t * 6 - 15) + 10);
  }

  noise2d(x, y, salt = 0) {
    const xi = Math.floor(x);
    const yi = Math.floor(y);
    const fx = x - xi;
    const fy = y - yi;

    const g00 = this.grad(xi, yi, salt);
    const g10 = this.grad(xi + 1, yi, salt);
    const g01 = this.grad(xi, yi + 1, salt);
    const g11 = this.grad(xi + 1, yi + 1, salt);

    const v00 = g00[0] * fx + g00[1] * fy;
    const v10 = g10[0] * (fx - 1) + g10[1] * fy;
    const v01 = g01[0] * fx + g01[1] * (fy - 1);
    const v11 = g11[0] * (fx - 1) + g11[1] * (fy - 1);

    const u = NoiseField.fade(fx);
    const v = NoiseField.fade(fy);
    const a = v00 + (v10 - v00) * u;
    const b = v01 + (v11 - v01) * u;
    return a + (b - a) * v;
  }

  fbm(x, y, octaves = 5, lacunarity = 2, gain = 0.5, salt = 0) {
    let amplitude = 1;
    let frequency = 1;
    let total = 0;
    let norm = 0;
    for (let o = 0; o < octaves; o++) {
      total += amplitude * this.noise2d(x * frequency, y * frequency, salt + o * 101);
      norm += amplitude;
      amplitude *= gain;
      frequency *= lacunarity;
    }
    return norm <= 0 ? 0 : total / norm;
  }

  ridged(x, y, octaves = 4, salt = 0) {
    let amplitude = 0.5;
    let frequency = 1;
    let total = 0;
    let norm = 0;
    for (let o = 0; o < octaves; o++) {
      const n = 1 - Math.abs(this.noise2d(x * frequency, y * frequency, salt + o * 37));
      total += n * n * amplitude;
      norm += amplitude;
      amplitude *= 0.5;
      frequency *= 2;
    }
    return Math.min(Math.max(total / Math.max(norm, 0.0001), 0), 1);
  }

  static smoothstep(edge0, edge1, x) {
    if (Math.abs(edge0 - edge1) < 1e-7) return x < edge0 ? 0 : 1;
    const t = Math.min(Math.max((x - edge0) / (edge1 - edge0), 0), 1);
    return t * t * (3 - 2 * t);
  }
}

export const PARAMS = {
  peakHeight: 420,
  worldSize: 3,
  scale: 0.0016,
  ridgeStrength: 1.05,
  seaLevel: 0,
  seed: 20240118,
};

// Unscaled "terrain potential". Mirrors _raw_field().
export function rawField(nf, worldX, worldZ, half, ridgeAmt) {
  const s = PARAMS.scale;
  const r = Math.min(Math.max(Math.hypot(worldX, worldZ) / half, 0), 1);

  const base = nf.fbm(worldX * s, worldZ * s, 5, 2, 0.5, 0) * 0.5 + 0.5;
  const ridges = nf.ridged(worldX * s * 1.7, worldZ * s * 1.7, 4, 11);
  const detail = nf.fbm(worldX * s * 6, worldZ * s * 6, 3, 2, 0.45, 31) * 0.08;

  let n = base * base * 1.15 + ridges * ridges * ridgeAmt * 0.9 + detail;

  const ang = Math.atan2(worldZ, worldX);
  const warp = nf.noise2d(Math.cos(ang) * 2.2 + 9.1, Math.sin(ang) * 2.2 - 3.4, 41);
  const rr = Math.min(1, r * (1 + 0.24 * warp));
  n *= 1 - NoiseField.smoothstep(0.55, 1.0, rr);

  const band = Math.abs(nf.fbm(worldX * s * 0.8 + 4.2, worldZ * s * 0.8 - 1.7, 3, 2, 0.5, 71));
  const valley = 1 - NoiseField.smoothstep(0, 0.16, band);
  n -= valley * 0.22 * (1 - rr);
  return n;
}

function calibrate(nf, half, ridgeAmt) {
  const samples = 72;
  const step = (half * 2) / (samples - 1);
  const vals = new Float32Array(samples * samples);
  let i = 0;
  for (let y = 0; y < samples; y++) {
    const wz = -half + y * step;
    for (let x = 0; x < samples; x++) {
      const wx = -half + x * step;
      vals[i++] = rawField(nf, wx, wz, half, ridgeAmt);
    }
  }
  const sorted = Array.from(vals).sort((a, b) => a - b);
  const lo = sorted[Math.floor(sorted.length * LAND_PERCENTILE / 100)];
  const hi = sorted[Math.min(sorted.length - 1, Math.floor(sorted.length * PEAK_PERCENTILE / 100))];
  return [lo, hi];
}

// Builds the height field on a `size` x `size` grid (1 m spacing).
export function buildHeights(size, onProgress) {
  const nf = new NoiseField(PARAMS.seed);
  const half = size * 0.5;
  const [lo, hiRaw] = calibrate(nf, half, PARAMS.ridgeStrength);
  const hi = Math.max(hiRaw, lo + 0.0001);
  const peak = PARAMS.peakHeight;
  const sea = PARAMS.seaLevel;

  const heights = new Float32Array(size * size);
  let minH = Infinity;
  let maxH = -Infinity;
  for (let y = 0; y < size; y++) {
    const worldZ = y - half;
    for (let x = 0; x < size; x++) {
      const worldX = x - half;
      const n = rawField(nf, worldX, worldZ, half, PARAMS.ridgeStrength);
      const e = Math.min(Math.max((n - lo) / (hi - lo), 0), 1);
      const h = sea + FLOOR_HEIGHT + (sea + peak - (sea + FLOOR_HEIGHT)) * e;
      heights[y * size + x] = h;
      if (h < minH) minH = h;
      if (h > maxH) maxH = h;
    }
    if (onProgress && (y & 31) === 0) onProgress(y / size);
  }
  return { heights, size, minH, maxH };
}

// Bilinear height lookup in world space.
export function heightAt(world, x, z) {
  const { heights, size } = world;
  const half = size * 0.5;
  const px = Math.min(Math.max(x + half, 0), size - 2);
  const pz = Math.min(Math.max(z + half, 0), size - 2);
  const x0 = Math.floor(px);
  const z0 = Math.floor(pz);
  const fx = px - x0;
  const fz = pz - z0;
  const h00 = heights[z0 * size + x0];
  const h10 = heights[z0 * size + x0 + 1];
  const h01 = heights[(z0 + 1) * size + x0];
  const h11 = heights[(z0 + 1) * size + x0 + 1];
  const a = h00 + (h10 - h00) * fx;
  const b = h01 + (h11 - h01) * fx;
  return a + (b - a) * fz;
}
