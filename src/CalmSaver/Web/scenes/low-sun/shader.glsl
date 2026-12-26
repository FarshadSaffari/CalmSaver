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

// Coverage of a line whose center is dPx pixels away.
float lineCov(float dPx, float halfWidthPx) {
  return 1.0 - smoothstep(halfWidthPx - 0.65, halfWidthPx + 0.65, abs(dPx));
}

void emit(float linear) {
  float srgb = pow(clamp(linear * u_opacity, 0.0, 1.0), 1.0 / 2.2);
  fragColor = vec4(vec3(srgb), 1.0);
}

// Illuminated contours: height lines facing the sun are bright and thick, lines in shadow almost vanish.
float relief(vec2 p, float t) {
  vec2 q = p * 0.72 + vec2(t * 0.10, -t * 0.06);
  vec2 warp = vec2(perlin2(q * 0.8 + vec2(1.7, 9.2)), perlin2(q * 0.8 + vec2(8.3, 2.8)));
  q += (0.15 + 0.75 * u_amplitude) * warp;
  float broad = perlin2(q * 0.85 + vec2(0.0, t * 0.03));
  float ridge = 1.0 - sqrt(perlin2(q * 1.05 + vec2(4.7, -3.1)) * perlin2(q * 1.05 + vec2(4.7, -3.1)) + 0.006) * 2.1;
  float detail = perlin2(q * 2.3 - vec2(2.9, 6.1));
  return 0.62 * broad + 0.40 * ridge + 0.13 * detail;
}

void main() {
  vec2 p = 2.0 * (gl_FragCoord.xy - 0.5 * u_resolution) / u_resolution.y;
  float px = 2.0 / u_resolution.y;
  float t = u_time * (0.04 + 0.42 * u_speed);
  float w = mix(0.6, 1.5, u_lineWeight);

  float h = relief(p, t);
  vec2 g = vec2(relief(p + vec2(px, 0.0), t) - h, relief(p + vec2(0.0, px), t) - h);
  float grad = max(length(g), 1e-6);

  // The sun goes around the landscape slowly.
  float a = 2.3 + t * 0.05;
  float facing = -dot(g / grad, vec2(cos(a), sin(a)));
  float light = smoothstep(-0.35, 1.0, facing);
  float steep = smoothstep(0.10, 1.10, grad / px);

  float gap = mix(0.074, 0.022, u_density);
  float d = (h / gap - floor(h / gap + 0.5)) * gap / grad;
  float room = gap / grad;
  float halfW = min(mix(0.38, 1.40, light * light) * w * u_resolution.y / 1080.0, room * 0.36);
  float line = lineCov(d, max(halfW, 0.40));
  float lum = mix(0.045, 0.95, light * light * mix(0.45, 1.0, steep));

  emit(line * lum * mix(0.6, 1.0, u_contrast));
}
