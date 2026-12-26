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

// A beach from above, drawn with the level lines of one field. The field always grows toward the sea,
// so lines can squeeze together, spread and push each other, but they can never cross.
const float TAU = 6.28318530718;

// Rest position of the lines. They sit closer together near the waterline (S = 0).
float restLines(float S) {
  const float NEAR = 0.170;
  return S > 0.0 ? log(1.0 + 0.24 / NEAR * S) / 0.24 : -log(1.0 - 0.55 / NEAR * S) / 0.55;
}

// Returns the field in x, how tightly a wave squeezes the lines in y, and the distance to the shore in z.
vec3 beach(vec2 p, float t, float lines) {
  // The shore and the sand stand still. Only the water moves.
  float l = dot(p, vec2(0.80, 0.60));
  float S = dot(p, vec2(-0.60, 0.80)) + 0.52 - 0.30 * cos(l * 1.25 - 0.35) - 0.15 * perlin2(vec2(l * 0.9, 3.7))
          - 0.030 * perlin2(vec2(l * 3.1, 6.2));
  float open = smoothstep(0.0, 0.60, S);

  // Small static bends away from the shore keep the lines from looking parallel.
  float B = restLines(S) + 0.26 * perlin2(vec2(l * 0.9, S * 0.8) + 4.0) * smoothstep(0.0, 0.5, abs(S));
  B += open * u_amplitude * 0.16 * perlin2(vec2(l * 1.4, S * 1.3 + t * 0.10));

  // Weak swell: a soft squeeze that travels through the lines and dies out before the shore.
  const float SHARP = 0.42;
  float q = B + 0.30 * l + 0.5 * perlin2(vec2(l * 0.85, 9.1)) + t * 0.42;
  float set = 0.55 + 0.60 * perlin2(vec2(l * 0.8, q * 0.45));
  float A = clamp(set, 0.05, 0.95) * mix(0.15, 0.95, u_amplitude) * open;
  float th = TAU * q;
  float wave = 2.0 * atan(SHARP * sin(th), 1.0 - SHARP * cos(th));
  float squeeze = 1.0 + A * ((1.0 - SHARP * SHARP) / (1.0 - 2.0 * SHARP * cos(th) + SHARP * SHARP) - 1.0);
  return vec3(lines * (B + A * wave / TAU), squeeze, S);
}

void main() {
  vec2 p = 2.0 * (gl_FragCoord.xy - 0.5 * u_resolution) / u_resolution.y;
  float px = 2.0 / u_resolution.y;
  float t = u_time * (0.04 + 0.42 * u_speed);
  float w = mix(0.6, 1.5, u_lineWeight);
  float lines = floor(mix(4.0, 11.0, u_density));

  // OLED care: the whole picture wanders a few pixels over many minutes, too slowly to see.
  p += 0.022 * vec2(sin(u_time * 0.0071), cos(u_time * 0.0053));

  vec3 f = beach(p, t, lines);
  float gx = beach(p + vec2(px, 0.0), t, lines).x - f.x;
  float gy = beach(p + vec2(0.0, px), t, lines).x - f.x;
  float grad = max(length(vec2(gx, gy)), 1e-5);

  float n = floor(f.x + 0.5);
  float d = (f.x - n) / grad;
  float tight = smoothstep(0.95, 1.75, f.y);
  float sea = smoothstep(-0.10, 0.10, f.z);
  float edge = 1.0 - step(0.5, abs(n));

  float lum = mix(0.045, mix(0.075, 0.42, tight), sea);
  lum = max(lum, 0.62 * edge);
  float halfW = mix(mix(0.44, 0.62, tight), 0.90, edge) * w;
  halfW = min(halfW, 0.32 / grad);
  emit(lineCov(d, halfW) * lum * mix(0.6, 1.0, u_contrast));
}
