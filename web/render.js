// Render pipeline: shadowed forward rendering + a small post-processing chain.
//
//   scene -> bloom (soft golden halos on lanterns, the rift, the pillar)
//         -> tone map + sRGB (OutputPass)
//         -> cinematic grade (vignette, film grain, gentle teal/orange split)
//
// The grade is a single custom ShaderPass so it costs one full-screen quad.

import * as THREE from './vendor/three.module.js';
import { EffectComposer } from './vendor/postprocessing/EffectComposer.js';
import { RenderPass } from './vendor/postprocessing/RenderPass.js';
import { ShaderPass } from './vendor/postprocessing/ShaderPass.js';
import { UnrealBloomPass } from './vendor/postprocessing/UnrealBloomPass.js';
import { OutputPass } from './vendor/postprocessing/OutputPass.js';

// ---------------------------------------------------------------------------
// The grade
// ---------------------------------------------------------------------------

export const GradeShader = {
  name: 'CinematicGrade',
  uniforms: {
    tDiffuse: { value: null },
    uTime: { value: 0 },
    uVignette: { value: 0.85 },
    uGrain: { value: 0.035 },
    uWarm: { value: 0.08 },
    uContrast: { value: 1.06 },
    uSaturation: { value: 1.04 },
    uFade: { value: 0.0 },
  },
  vertexShader: /* glsl */ `
    varying vec2 vUv;
    void main() {
      vUv = uv;
      gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0);
    }
  `,
  fragmentShader: /* glsl */ `
    uniform sampler2D tDiffuse;
    uniform float uTime;
    uniform float uVignette;
    uniform float uGrain;
    uniform float uWarm;
    uniform float uContrast;
    uniform float uSaturation;
    uniform float uFade;
    varying vec2 vUv;

    float hash(vec2 p) {
      return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
    }

    void main() {
      vec3 col = texture2D(tDiffuse, vUv).rgb;

      // --- Teal shadows / warm highlights: the classic cinematic split ---
      float luma = dot(col, vec3(0.2126, 0.7152, 0.0722));
      vec3 shadowTint = vec3(0.90, 1.00, 1.08);
      vec3 highTint = vec3(1.07, 1.01, 0.92);
      vec3 split = mix(shadowTint, highTint, smoothstep(0.15, 0.75, luma));
      col *= mix(vec3(1.0), split, 0.55);
      col *= mix(vec3(1.0), vec3(1.06, 1.0, 0.94), uWarm);

      // --- Saturation + contrast ---
      col = mix(vec3(luma), col, uSaturation);
      col = (col - 0.5) * uContrast + 0.5;

      // --- Vignette ---
      vec2 d = vUv - 0.5;
      float vig = 1.0 - dot(d, d) * uVignette * 1.4;
      col *= clamp(vig, 0.0, 1.0);

      // --- Film grain (animated, luminance weighted) ---
      float g = hash(vUv * vec2(1920.0, 1080.0) + fract(uTime) * 91.7) - 0.5;
      col += g * uGrain * (0.4 + luma * 0.8);

      // --- Fade to black (used between shots) ---
      col *= (1.0 - uFade);

      gl_FragColor = vec4(max(col, 0.0), 1.0);
    }
  `,
};

// ---------------------------------------------------------------------------
// Pipeline
// ---------------------------------------------------------------------------

export function createPipeline(renderer, scene, camera) {
  const size = renderer.getSize(new THREE.Vector2());
  const target = new THREE.WebGLRenderTarget(size.x, size.y, {
    type: THREE.HalfFloatType,
    samples: 4,
  });

  const composer = new EffectComposer(renderer, target);
  composer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
  composer.setSize(size.x, size.y);

  const renderPass = new RenderPass(scene, camera);
  composer.addPass(renderPass);

  const bloom = new UnrealBloomPass(
    new THREE.Vector2(size.x, size.y),
    0.62,   // strength
    0.72,   // radius
    0.82,   // threshold
  );
  composer.addPass(bloom);

  const output = new OutputPass();
  composer.addPass(output);

  const grade = new ShaderPass(GradeShader);
  composer.addPass(grade);

  return {
    composer,
    bloom,
    grade,
    renderPass,
    setSize(w, h) {
      composer.setSize(w, h);
      bloom.setSize(w, h);
    },
    render(dt, t) {
      grade.uniforms.uTime.value = t;
      composer.render(dt);
    },
    setBloom(strength, radius, threshold) {
      bloom.strength = strength;
      bloom.radius = radius;
      bloom.threshold = threshold;
    },
  };
}
