#version 300 es
precision highp float;

uniform vec2 u_resolution;
uniform float u_time;
uniform float u_speed;
uniform float u_density;
uniform float u_lineWeight;
uniform float u_contrast;
uniform float u_amplitude;
uniform float u_opacity;

out vec4 fragColor;

float hash12(vec2 p) {
  vec3 p3 = fract(vec3(p.xyx) * 0.1031);
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.x + p3.y) * p3.z);
}

vec2 grad2(vec2 ip) {
  float a = hash12(ip) * 6.28318530718;
  return vec2(cos(a), sin(a));
}

float perlin2(vec2 p) {
  vec2 i = floor(p);
  vec2 f = p - i; // Not fract(p): it can disagree with floor(p) at a cell border.
  vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);

  float n00 = dot(grad2(i + vec2(0.0, 0.0)), f - vec2(0.0, 0.0));
  float n10 = dot(grad2(i + vec2(1.0, 0.0)), f - vec2(1.0, 0.0));
  float n01 = dot(grad2(i + vec2(0.0, 1.0)), f - vec2(0.0, 1.0));
  float n11 = dot(grad2(i + vec2(1.0, 1.0)), f - vec2(1.0, 1.0));

  return mix(mix(n00, n10, u.x), mix(n01, n11, u.x), u.y) * 1.4142135;
}

float fbm4(vec2 p) {
  const mat2 rot = mat2(1.6, 1.2, -1.2, 1.6);
  float sum = 0.0;
  float amp = 1.0;
  float norm = 0.0;
  for (int i = 0; i < 4; i++) {
    sum += amp * perlin2(p);
    norm += amp;
    amp *= 0.48;
    p = rot * p;
  }
  return sum / norm;
}

float fbm3(vec2 p) {
  const mat2 rot = mat2(1.6, 1.2, -1.2, 1.6);
  float sum = 0.0;
  float amp = 1.0;
  float norm = 0.0;
  for (int i = 0; i < 3; i++) {
    sum += amp * perlin2(p);
    norm += amp;
    amp *= 0.5;
    p = rot * p;
  }
  return sum / norm;
}

float topoField(vec2 p, float t, float warpScale) {
  vec2 drift = vec2(t * 0.14, -t * 0.09);
  vec2 w = vec2(
    fbm3(p * 0.75 + vec2(2.1, -1.3) + drift),
    fbm3(p * 0.75 + vec2(-3.4, 1.9) - drift * 0.8)
  );
  vec2 pw = p + (0.12 + 0.42 * warpScale) * w;
  float baseNoise = fbm4(pw * 1.15 + vec2(t * 0.04, t * 0.03));
  float swellA = sin(1.85 * pw.x + 0.85 * pw.y - t * 0.42);
  float swellB = sin(0.95 * pw.x - 1.55 * pw.y + 0.7 + t * 0.25);
  return 0.58 * baseNoise + 0.28 * swellA + 0.14 * swellB;
}

float contourCov(float h, float grad, float stepVal, float halfWidthPx, float aaPx) {
  float v = h / stepVal;
  float dVal = abs(v - round(v)) * stepVal;
  float dPx = dVal / max(grad, 1e-5);
  return 1.0 - smoothstep(halfWidthPx - aaPx, halfWidthPx + aaPx, dPx);
}

void main() {
  vec2 p = 2.0 * (gl_FragCoord.xy - 0.5 * u_resolution) / u_resolution.y;
  float px = 2.0 / u_resolution.y;
  float t = u_time * (0.04 + 0.42 * u_speed);

  float h = topoField(p, t, u_amplitude);
  float hx = topoField(p + vec2(px, 0.0), t, u_amplitude);
  float hy = topoField(p + vec2(0.0, px), t, u_amplitude);
  float grad = length(vec2(hx - h, hy - h));

  float stepMinor = mix(0.115, 0.036, u_density);
  float stepMajor = stepMinor * 5.0;

  float wScale = mix(0.55, 1.45, u_lineWeight);
  float minor = contourCov(h, grad, stepMinor, 0.46 * wScale, 0.65);
  float major = contourCov(h, grad, stepMajor, 0.86 * wScale, 0.72);

  float minorLum = mix(0.05, 0.16, u_contrast);
  float majorLum = mix(0.55, 0.96, u_contrast);
  float linear = max(minor * minorLum, major * majorLum) * u_opacity;

  float srgb = pow(clamp(linear, 0.0, 1.0), 1.0 / 2.2);
  fragColor = vec4(vec3(srgb), 1.0);
}
