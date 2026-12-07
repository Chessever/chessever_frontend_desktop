#version 460 core

// Tessera board surfaces. Rendered once per (theme, size) into a texture
// that every board of that size shares, so cost here is paid once, never
// per frame.

#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 uSize;
uniform vec4 uLight;
uniform vec4 uDark;
uniform vec4 uChipA;
uniform vec4 uChipB;
uniform vec4 uChipC;
uniform float uStyle; // 1 grain, 2 terrazzo, 3 ink
uniform float uSeed;
uniform float uGrain;

out vec4 fragColor;

float hash12(vec2 p) {
  vec3 p3 = fract(vec3(p.xyx) * 0.1031);
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
  vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.xx + p3.yz) * p3.zy);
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

// Nearest and second-nearest feature distances, plus the nearest cell id.
vec4 voronoi(vec2 p) {
  vec2 ip = floor(p);
  vec2 fp = fract(p);
  float f1 = 8.0;
  float f2 = 8.0;
  vec2 id = vec2(0.0);
  for (int y = -1; y <= 1; y++) {
    for (int x = -1; x <= 1; x++) {
      vec2 g = vec2(float(x), float(y));
      vec2 r = g + hash22(ip + g) - fp;
      float d = length(r);
      if (d < f1) {
        f2 = f1;
        f1 = d;
        id = ip + g;
      } else if (d < f2) {
        f2 = d;
      }
    }
  }
  return vec4(f1, f2, id);
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec2 b = frag / uSize * 8.0; // one unit per square
  vec2 seed = vec2(uSeed * 13.7, uSeed * 7.3);

  // Ink: the square edges wobble like a hand-pulled print.
  vec2 bq = b;
  if (uStyle > 2.5) {
    vec2 w = vec2(fbm(b * 2.6 + seed), fbm(b * 2.6 + seed + 5.2)) - 0.5;
    bq = clamp(b + w * 0.07, vec2(0.0), vec2(7.9999));
  }
  vec2 cell = floor(bq);
  bool dark = mod(cell.x + cell.y, 2.0) > 0.5;
  vec3 base = dark ? uDark.rgb : uLight.rgb;

  // Every square is its own tile, very slightly different in tone.
  base *= 1.0 + (hash12(cell + seed) - 0.5) * 0.035;

  if (uStyle > 1.5 && uStyle < 2.5) {
    // Terrazzo: angular chips (Voronoi cell interiors, F2 - F1) in two
    // sizes, set in the square's own binder color.
    // Chips are generated per square, so every square is cut from its own
    // pour and the checker pattern stays crisp.
    float strength = dark ? 0.26 : 0.2;
    vec2 local = fract(bq) + hash22(cell + seed) * 37.0;
    for (int layer = 0; layer < 2; layer++) {
      float scale = layer == 0 ? 3.6 : 9.0;
      float keep = layer == 0 ? 0.6 : 0.78;
      vec4 v = voronoi(local * scale + float(layer) * 31.7);
      float gap = 0.09 + 0.06 * vnoise(b * scale * 3.0);
      float chip = smoothstep(gap - 0.03, gap + 0.03, v.y - v.x);
      vec2 id = v.zw;
      float present = step(keep, hash12(id + 11.3 + float(layer)));
      float pick = hash12(id + 3.1);
      vec3 c = pick < 0.34 ? uChipA.rgb : (pick < 0.67 ? uChipB.rgb : uChipC.rgb);
      // Each chip is a slightly different stone.
      c *= 0.9 + 0.2 * hash12(id + 5.9);
      base = mix(base, mix(base, c, strength), chip * present);
    }
    // Sand: sparse light and dark specks in the binder.
    float sand = hash12(floor(b * 90.0) + seed);
    base *= 1.0 + step(0.94, sand) * 0.05 - step(sand, 0.04) * 0.04;
  }

  if (uStyle > 2.5) {
    if (dark) {
      // Wash: uneven ink, pooled darker along the square's edges.
      vec2 q = fract(bq);
      float e = min(min(q.x, 1.0 - q.x), min(q.y, 1.0 - q.y));
      base *= 0.86 + 0.28 * fbm(b * 1.7 + seed + 3.3);
      base *= 1.0 - (1.0 - smoothstep(0.0, 0.09, e)) * 0.16;
    } else {
      // Paper fibres: noise stretched along the x axis.
      float fibre = fbm(vec2(b.x * 3.0, b.y * 26.0) + seed);
      base *= 0.985 + 0.03 * fibre;
    }
  }

  // Grain on every material, so the surface never bands and reads as a
  // material instead of a fill.
  base += (hash12(floor(frag) + seed * 3.0) - 0.5) * uGrain;

  fragColor = vec4(clamp(base, 0.0, 1.0), 1.0);
}
