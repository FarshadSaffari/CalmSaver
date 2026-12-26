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

void main() {
  vec2 p = 2.0 * (gl_FragCoord.xy - 0.5 * u_resolution) / u_resolution.y;
  float asp = u_resolution.x / u_resolution.y;
  float t = u_time * (0.04 + 0.42 * u_speed);
  float w = mix(0.6, 1.5, u_lineWeight);

  float horizon = -0.22 + 0.012 * sin(t * 0.05);
  // The moon crosses the sky and changes phase, both very slowly.
  float go = t * 0.012;
  vec2 m = vec2(0.62 * asp * sin(go * 2.1 + 0.55), 0.34 + 0.10 * cos(go * 3.0));
  float R = 0.40;
  float lum = 0.0;

  if (p.y > horizon) {
    vec2 v = (p - m) / R;
    float r2 = dot(v, v);
    if (r2 < 1.0) {
      float zc = sqrt(1.0 - r2);
      float ph = 0.95 + 0.75 * sin(go * 5.0);
      float light = clamp(dot(vec3(v, zc), normalize(vec3(sin(ph), 0.22, cos(ph)))), 0.0, 1.0);
      vec2 sp = v * (1.35 + 0.35 * r2) + vec2(go * 2.0, 0.0);
      float seas = perlin2(sp * 1.6 + 3.0) + 0.5 * perlin2(sp * 3.4 + 8.0);
      float field = (v.y + 0.085 * seas * u_amplitude * 1.6) * mix(15.0, 42.0, u_density);
      float d = (field - floor(field + 0.5)) / max(fwidth(field), 1e-5);
      float shade = pow(light, 0.75) * (0.80 + 0.55 * clamp(seas, -0.8, 0.4));
      lum = lineCov(d, mix(0.42, 1.05, shade) * w) * shade;
      lum = max(lum, lineCov(d, 0.40 * w) * 0.022);
      float limb = (1.0 - sqrt(r2)) * R * 0.5 * u_resolution.y;
      lum = max(lum * smoothstep(1.0, 3.5, limb), lineCov(limb - 1.6, 0.55 * w) * max(0.03, 0.75 * smoothstep(0.0, 0.55, light)));
    }
  } else {
    float depth = horizon - p.y;
    float z = 0.16 / (depth + 0.012);
    float wave = u_amplitude * (0.55 * perlin2(vec2(p.x * z * 1.1 + t * 0.35, z * 2.3 - t * 0.9))
                              + 0.30 * perlin2(vec2(p.x * z * 2.7 - t * 0.5, z * 4.9 - t * 1.4)));
    float field = log(depth + 0.030) * mix(9.0, 24.0, u_density) + wave * 0.9 - t * 0.10;
    float row = floor(field + 0.5);
    float gfield = max(fwidth(field), 1e-5);
    float line = lineCov((field - row) / gfield, mix(0.45, 0.85, smoothstep(0.0, 0.7, depth)) * w)
               * (1.0 - 0.7 * smoothstep(0.18, 0.45, gfield));

    // Glitter: each row catches the moon in short, moving pieces that spread toward the viewer.
    float spread = 0.10 + 0.52 * depth;
    float offset = (p.x - m.x) / spread;
    float glint = perlin2(vec2(p.x * mix(9.0, 3.2, smoothstep(0.0, 0.7, depth)) + row * 13.7, row * 0.37 + t * 0.95));
    float path = exp(-offset * offset * 0.9);
    float lit = smoothstep(0.02, 0.22, glint + 0.62 * path - 0.36) * path;
    float faint = 0.030 * smoothstep(0.0, 0.06, depth) * (0.6 + 0.8 * smoothstep(-0.2, 0.5, wave));
    lum = line * max(lit * 0.92, faint);
    lum = max(lum, lineCov(depth * 0.5 * u_resolution.y - 1.0, 0.45 * w) * (0.06 + 0.5 * exp(-pow((p.x - m.x) / 0.30, 2.0))));
  }
  emit(lum * mix(0.6, 1.0, u_contrast));
}
