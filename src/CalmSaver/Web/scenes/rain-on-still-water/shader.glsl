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

vec2 hash22(vec2 p) {
  vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.xx + p3.yz) * p3.zy);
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

// A pond in slow rain, drawn with the level lines of one field: the distance to the nearest drops, with soft
// joins. A ripple is a squeeze that travels outward through the lines, so they push each other and never cross.
const float TAU = 6.28318530718;

// Point on the pond under a screen position, seen from 3 units above, looking 23 degrees down.
vec2 pond(vec2 ndc) {
  const float tanHalf = 0.34;
  const float sinP = 0.3907;
  const float cosP = 0.9205;
  float drop = sinP - ndc.y * tanHalf * cosP;
  return 3.0 / max(drop, 0.02) * vec2(ndc.x * tanHalf, cosP + ndc.y * tanHalf * sinP);
}

// Returns the field in x and how tightly a ripple squeezes the lines in y.
vec2 water(vec2 g, float t, float asp, float lines) {
  const int DROPS = 9;
  float sum = 0.0;
  float ripple = 0.0;
  for (int i = 0; i < DROPS; i++) {
    float fi = float(i);
    float period = 52.0 + 22.0 * hash12(vec2(fi, 1.0));
    float c = t / period + hash12(vec2(fi, 2.0));
    float id = floor(c);
    float age = (c - id) * period;
    vec2 k = hash22(vec2(fi * 3.7, id * 1.3 + 5.0));
    vec2 pos = pond(vec2((2.0 * k.x - 1.0) * asp * 0.95, mix(-0.85, 0.55, k.y)));
    // A drop sinks in, holds its rings for a while and lets its neighbors take the space back.
    float away = 9.0 * (1.0 - smoothstep(0.0, 18.0, age)) + 9.0 * smoothstep(period - 20.0, period, age);
    float r = length(g - pos) + away;
    float weight = exp(-r / 0.34);
    sum += weight;
    ripple += weight * exp(-pow((age - 19.0 - r * 1.6) / 8.0, 2.0));
  }
  float D = -0.34 * log(sum + 1e-34) + 0.10 * perlin2(g * 0.55 + vec2(0.0, t * 0.02));
  ripple /= sum + 1e-34;

  const float SHARP = 0.55;
  float B = 2.6 * log(1.0 + max(D + 0.6, 0.0) * 0.55);
  float th = TAU * (B - t * 0.22);
  float A = mix(0.30, 0.95, u_amplitude) * (0.50 + 0.50 * ripple) * (1.0 - smoothstep(1.6, 4.2, D));
  float wave = 2.0 * atan(SHARP * sin(th), 1.0 - SHARP * cos(th));
  float squeeze = 1.0 + A * ((1.0 - SHARP * SHARP) / (1.0 - 2.0 * SHARP * cos(th) + SHARP * SHARP) - 1.0);
  return vec2(lines * (B + A * wave / TAU), squeeze);
}

void main() {
  vec2 ndc = 2.0 * (gl_FragCoord.xy - 0.5 * u_resolution) / u_resolution.y;
  float px = 2.0 / u_resolution.y;
  float asp = u_resolution.x / u_resolution.y;
  float t = u_time * (0.10 + 1.10 * u_speed);
  float w = mix(0.6, 1.5, u_lineWeight);
  float lines = floor(mix(4.0, 11.0, u_density));

  vec2 g = pond(ndc);
  vec2 f = water(g, t, asp, lines);
  float gx = water(pond(ndc + vec2(px, 0.0)), t, asp, lines).x - f.x;
  float gy = water(pond(ndc + vec2(0.0, px)), t, asp, lines).x - f.x;
  float grad = max(length(vec2(gx, gy)), 1e-5);

  float d = (f.x - floor(f.x + 0.5)) / grad;
  float tight = smoothstep(0.85, 2.3, f.y);
  float halfW = min(mix(0.44, 0.84, tight) * w, 0.32 / grad);
  float far = 1.0 - smoothstep(9.0, 28.0, g.y);
  emit(lineCov(d, halfW) * mix(0.070, 0.90, tight) * far * mix(0.6, 1.0, u_contrast));
}
