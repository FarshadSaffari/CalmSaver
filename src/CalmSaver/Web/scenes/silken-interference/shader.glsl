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

float fbm2(vec2 p) {
  const mat2 rot = mat2(1.6, 1.2, -1.2, 1.6);
  return (perlin2(p) + 0.5 * perlin2(rot * p)) / 1.5;
}

float fbm3(vec2 p) {
  const mat2 rot = mat2(1.6, 1.2, -1.2, 1.6);
  float sum = 0.0;
  float amp = 1.0;
  float norm = 0.0;
  for (int i = 0; i < 3; i++) {
    sum += amp * perlin2(p);
    norm += amp;
    amp *= 0.45;
    p = rot * p;
  }
  return sum / norm;
}

float silkenField(vec2 p, float t, float warpScale) {
  vec2 d1 = vec2(t * 0.12, -t * 0.08);
  vec2 w1 = vec2(
    fbm2(p * 0.55 + vec2(1.3, -2.7) + d1),
    fbm2(p * 0.55 + vec2(-4.1, 3.2) - d1 * 0.9)
  );
  vec2 p1 = p + (0.25 + 0.72 * warpScale) * w1;

  vec2 w2 = vec2(
    fbm2(p1 * 0.90 + vec2(5.7, 1.4) - d1 * 0.6),
    fbm2(p1 * 0.90 + vec2(-2.2, -4.8) + d1 * 0.7)
  );
  vec2 p2 = p1 + (0.10 + 0.32 * warpScale) * w2;

  return 0.55 * sin(2.4 * p2.x + 0.9 * p2.y - t * 0.85)
       + 0.35 * sin(1.2 * p2.x - 2.1 * p2.y + 1.1 + t * 0.52)
       + 0.45 * fbm3(p2 * 0.85 + vec2(t * 0.04, -t * 0.03));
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

  float h = silkenField(p, t, u_amplitude);
  float hx = silkenField(p + vec2(px, 0.0), t, u_amplitude);
  float hy = silkenField(p + vec2(0.0, px), t, u_amplitude);
  float grad = length(vec2(hx - h, hy - h));

  float stepVal = mix(0.088, 0.028, u_density);
  float wScale = mix(0.55, 1.45, u_lineWeight);
  float lines = contourCov(h, grad, stepVal, 0.54 * wScale, 0.68);

  // Normalize slope relative to 1080p baseline so ribbons stay consistent across 1440p/4K displays
  float worldSlope = grad / px;
  float slopeW = smoothstep(0.95, 3.35, worldSlope);
  float lowLum = mix(0.18, 0.08, u_contrast);
  float highLum = mix(0.65, 0.98, u_contrast);
  float lum = mix(lowLum, highLum, slopeW);

  float linear = lines * lum * u_opacity;
  float srgb = pow(clamp(linear, 0.0, 1.0), 1.0 / 2.2);
  fragColor = vec4(vec3(srgb), 1.0);
}
