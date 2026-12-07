#version 460 core

// Tessera board effects. The board is rendered into uScene (and, for a
// dissolve, the previous board into uBefore); this shader redraws it with a
// displacement. Sampling a snapshot instead of using ImageFilter.shader keeps
// the effects working on every backend, including the web.

#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 uSize;      // board size, logical pixels
uniform vec2 uCenter;    // effect center, logical pixels
uniform float uT;        // progress, 0..1
uniform float uMode;     // 0 identity (orientation probe), 1 shockwave, 2 tremor, 3 dissolve
uniform float uSquare;   // square size, logical pixels
uniform float uStrength; // intensity multiplier
uniform vec4 uTint;      // light color for crests and edges
uniform float uFlipY;    // 1 when snapshot textures sample upside down (measured at load)

uniform sampler2D uScene;
uniform sampler2D uBefore;

out vec4 fragColor;

vec2 toUv(vec2 p) {
  vec2 uv = clamp(p / uSize, vec2(0.0), vec2(1.0));
  // Not an #ifdef: whether GLES render targets arrive flipped depends on the
  // engine version, so the package measures it once and passes it in.
  if (uFlipY > 0.5) {
    uv.y = 1.0 - uv.y;
  }
  return uv;
}

float hash12(vec2 p) {
  vec3 p3 = fract(vec3(p.xyx) * 0.1031);
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = fract(p);
  vec2 u = f * f * (3.0 - 2.0 * f);
  float a = hash12(i);
  float b = hash12(i + vec2(1.0, 0.0));
  float c = hash12(i + vec2(0.0, 1.0));
  float d = hash12(i + vec2(1.0, 1.0));
  return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
  float s = 0.0;
  float a = 0.5;
  for (int i = 0; i < 4; i++) {
    s += a * vnoise(p);
    p = p * 2.03 + vec2(17.1, 9.2);
    a *= 0.5;
  }
  return s;
}

void main() {
  vec2 p = FlutterFragCoord().xy;
  vec2 d = p - uCenter;
  float dist = length(d);
  vec4 color;

  if (uMode < 0.5) {
    // Identity: used once at load to measure texture orientation.
    color = texture(uScene, toUv(p));
  } else if (uMode < 1.5) {
    // Shockwave: a ring of displacement expanding from a capture, with a
    // slight chromatic split on the crest.
    // No added light: the ring is felt as refraction, not seen as a glow.
    float radius = uT * uSquare * 2.6;
    float k = (dist - radius) / (uSquare * 0.3);
    float fade = (1.0 - uT) * (1.0 - uT);
    float ring = exp(-k * k) * fade;
    vec2 dir = dist > 0.001 ? d / dist : vec2(0.0);
    float amp = ring * uSquare * 0.14 * uStrength;
    color = texture(uScene, toUv(p - dir * amp));
    color.r = texture(uScene, toUv(p - dir * amp * 1.25)).r;
    color.b = texture(uScene, toUv(p - dir * amp * 0.8)).b;
  } else if (uMode < 2.5) {
    // Tremor: heat haze swelling around a checked king, then settling.
    float falloff = 1.0 - smoothstep(uSquare * 0.4, uSquare * 1.7, dist);
    float env = sin(uT * 3.14159265) * falloff * uStrength;
    vec2 q = p / uSquare * 3.0;
    vec2 n = vec2(
      vnoise(q + vec2(uT * 9.0, 0.0)),
      vnoise(q + vec2(7.0, uT * 9.0))
    ) - 0.5;
    color = texture(uScene, toUv(p + n * uSquare * 0.16 * env));
    vec3 warm = color.rgb * vec3(1.08, 0.95, 0.9) + uTint.rgb * 0.05 * color.a;
    color.rgb = mix(color.rgb, warm, clamp(env, 0.0, 1.0) * 0.7);
  } else {
    // Dissolve: the old piece burns away into the new one inside a square.
    vec2 local = (p - (uCenter - vec2(uSquare * 0.5))) / uSquare;
    float inside =
      step(-0.05, local.x) * step(local.x, 1.05) *
      step(-0.05, local.y) * step(local.y, 1.05);
    float n = fbm(p / uSquare * 5.0);
    // fbm sits roughly in 0.18..0.86; sweep exactly that so every frame of
    // the dissolve shows change.
    float threshold = mix(0.18, 0.86, uT);
    float keepOld = smoothstep(threshold - 0.04, threshold + 0.04, n);
    vec4 after = texture(uScene, toUv(p));
    vec4 old = texture(uBefore, toUv(p));
    color = mix(after, mix(after, old, keepOld), inside);
    float edge = clamp(1.0 - abs(n - threshold) / 0.05, 0.0, 1.0);
    color.rgb += uTint.rgb * edge * inside * 0.9 * color.a * (1.0 - uT);
  }

  fragColor = color;
}
