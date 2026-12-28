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
  float sum = perlin2(p);
  p = rot * p;
  sum += 0.5 * perlin2(p);
  return sum / 1.5;
}

float fbm3(vec2 p) {
  const mat2 rot = mat2(1.6, 1.2, -1.2, 1.6);
  float sum = 0.0;
  float amp = 1.0;
  float norm = 0.0;
  for (int i = 0; i < 3; i++) {
    sum += amp * perlin2(p);
    norm += amp;
    amp *= 0.46;
    p = rot * p;
  }
  return sum / norm;
}

float terrainH(vec2 xz, float phase, float ampScale) {
  vec2 w = vec2(
    fbm2(xz * 0.055 + vec2(1.7, -0.9)),
    fbm2(xz * 0.055 + vec2(-2.3, 3.1))
  );
  vec2 pw = xz + 2.5 * w;
  float swellA = sin(0.24 * pw.x + 0.32 * pw.y - phase * 0.55);
  float swellB = sin(0.14 * pw.x - 0.21 * pw.y + 1.2 + phase * 0.30);
  float ridge = fbm3(pw * 0.085 + vec2(4.2, 1.8));
  float h = 1.32 + ampScale * (0.74 * swellA + 0.40 * swellB + 1.20 * ridge);
  return clamp(h, 0.02, 3.65);
}

float contourCov(float h, float grad, float stepVal, float halfWidthPx, float aaPx) {
  float v = h / stepVal;
  float dVal = abs(v - round(v)) * stepVal;
  float dPx = dVal / max(grad, 1e-5);
  return 1.0 - smoothstep(halfWidthPx - aaPx, halfWidthPx + aaPx, dPx);
}

void main() {
  vec2 ndc = (gl_FragCoord.xy - 0.5 * u_resolution) / (0.5 * u_resolution.y);
  float tanHalfVfov = 0.3443276; // tan(19 deg)
  float pitch = 0.2443461;       // 14 deg
  float sinP = sin(pitch);
  float cosP = cos(pitch);

  vec3 camFwd = vec3(0.0, -sinP, cosP);
  vec3 camRight = vec3(1.0, 0.0, 0.0);
  vec3 camUp = vec3(0.0, cosP, sinP);

  vec3 rd = normalize(camFwd + ndc.x * tanHalfVfov * camRight + ndc.y * tanHalfVfov * camUp);

  float travel = u_time * (0.12 + 1.25 * u_speed);
  float phase = u_time * (0.08 + 0.55 * u_speed);
  float ampScale = mix(0.42, 1.25, u_amplitude);

  vec3 camPos = vec3(0.0, 4.4, travel);

  // Early sky cull above max terrain height
  if (rd.y > 0.002) {
    fragColor = vec4(0.0, 0.0, 0.0, 1.0);
    return;
  }

  const int MAX_STEPS = 96;
  float t = 2.6;
  float tPrev = t;
  float tClear = 0.0; // The ray cannot meet the terrain before this distance.
  float hMax = min(1.32 + 2.34 * ampScale, 3.65);
  float maxSlope = 0.95 * ampScale; // Steeper than the terrain gets.
  float closing = maxSlope * length(rd.xz) - rd.y;
  bool hit = false;

  for (int i = 0; i < MAX_STEPS; i++) {
    vec3 p = camPos + rd * t;
    if (p.y <= hMax && t >= tClear) {
      float h = terrainH(p.xz, phase, ampScale);
      if (p.y <= h) {
        hit = true;
        break;
      }
      tClear = t + (p.y - h) / closing;
    }
    tPrev = t;
    t += 0.065 + 0.024 * t;
    if (t > 45.0) break;
  }

  if (!hit) {
    fragColor = vec4(0.0, 0.0, 0.0, 1.0);
    return;
  }

  float lo = tPrev;
  float hi = t;
  for (int b = 0; b < 6; b++) {
    float mid = 0.5 * (lo + hi);
    vec3 pm = camPos + rd * mid;
    if (pm.y <= terrainH(pm.xz, phase, ampScale)) {
      hi = mid;
    } else {
      lo = mid;
    }
  }

  float tFinal = 0.5 * (lo + hi);
  vec3 hitP = camPos + rd * tFinal;
  float zDist = tFinal * rd.z;

  // Analytical surface tangent gradient eliminates 2x2 quad artifacts and occlusion cliff blobs
  float eps = 0.025;
  float hx0 = terrainH(hitP.xz - vec2(eps, 0.0), phase, ampScale);
  float hx1 = terrainH(hitP.xz + vec2(eps, 0.0), phase, ampScale);
  float hz0 = terrainH(hitP.xz - vec2(0.0, eps), phase, ampScale);
  float hz1 = terrainH(hitP.xz + vec2(0.0, eps), phase, ampScale);
  float dhdx = (hx1 - hx0) / (2.0 * eps);
  float dhdz = (hz1 - hz0) / (2.0 * eps);

  vec3 N = normalize(vec3(-dhdx, 1.0, -dhdz));
  float denom = min(dot(rd, N), -0.025);
  float pxRayScale = (2.0 * tanHalfVfov) / u_resolution.y;
  vec3 dRdX = pxRayScale * camRight;
  vec3 dRdY = pxRayScale * camUp;
  vec3 dPx = tFinal * (dRdX - rd * (dot(dRdX, N) / denom));
  vec3 dPy = tFinal * (dRdY - rd * (dot(dRdY, N) / denom));
  float grad = length(vec2(dPx.y, dPy.y));
  float gradSafe = max(grad, 1e-5);

  float stepMinor = mix(0.115, 0.042, u_density);
  float stepMajor = stepMinor * 4.0;

  float wScale = mix(0.55, 1.45, u_lineWeight);
  float minorCov = contourCov(hitP.y, gradSafe, stepMinor, 0.45 * wScale, 0.65);
  float majorCov = contourCov(hitP.y, gradSafe, stepMajor, 0.78 * wScale, 0.70);

  float minorDensFade = smoothstep(1.3, 3.0, stepMinor / gradSafe);
  float majorDensFade = smoothstep(1.1, 2.4, stepMajor / gradSafe);
  float flatFade = smoothstep(0.00003, 0.00018, grad);

  float minor = minorCov * minorDensFade * flatFade;
  float major = majorCov * majorDensFade * flatFade;

  float minorLum = mix(0.06, 0.19, u_contrast);
  float majorLum = mix(0.55, 0.96, u_contrast);
  float lines = max(minor * minorLum, major * majorLum);

  float fog = exp(-pow(max(zDist - 5.5, 0.0) / 22.5, 1.75));
  float nearFade = smoothstep(2.6, 4.6, zDist);
  float linear = lines * fog * nearFade * u_opacity;

  float srgb = pow(clamp(linear, 0.0, 1.0), 1.0 / 2.2);
  fragColor = vec4(vec3(srgb), 1.0);
}
