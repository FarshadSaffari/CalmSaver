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
    amp *= 0.46;
    p = rot * p;
  }
  return sum / norm;
}

float ribbonHeight(float x, float z, float phase, float ampScale) {
  float warp = fbm2(vec2(x * 0.09 + 2.4, z * 0.09 - 1.5));
  float xw = x + 1.8 * warp;
  float swell = 0.62 * sin(0.34 * xw + 0.28 * z - phase * 0.85);
  float cross = 0.34 * sin(0.19 * xw - 0.24 * z + 0.8 + phase * 0.50);
  float ridge = 1.15 * fbm3(vec2(xw * 0.12 + 5.1, z * 0.11 + 0.7));
  float env = 0.55 + 0.45 * exp(-(x * x) / 220.0);
  return 1.05 + env * ampScale * (swell + cross + ridge);
}

void main() {
  float W = u_resolution.x;
  float H = u_resolution.y;
  float aspect = W / H;
  float px = gl_FragCoord.x;
  // Convert bottom-left gl_FragCoord.y to top-down screen pixel Y
  float py = H - gl_FragCoord.y;

  float camY = 3.55;
  float pitch = 0.2530727; // 14.5 deg
  float sinP = sin(pitch);
  float cosP = cos(pitch);
  float tanHalfVfov = 0.3443276; // tan(19 deg)

  float uPx = ((px / W) * 2.0 - 1.0) * aspect * tanHalfVfov;
  float uPxNext = (((px + 1.0) / W) * 2.0 - 1.0) * aspect * tanHalfVfov;

  float travel = u_time * (0.14 + 1.35 * u_speed);
  float phase = u_time * (0.10 + 0.85 * u_speed);
  float ampScale = mix(0.42, 1.25, u_amplitude);

  const int MAX_SLICES = 96;
  int activeSlices = clamp(int(mix(44.0, 92.0, u_density) + 0.5), 32, MAX_SLICES);
  float zFar = 36.0;
  float zNear = 4.9;

  float wScale = mix(0.55, 1.45, u_lineWeight);
  float contrastScale = mix(0.55, 1.0, u_contrast);

  float col = 0.0;
  float visible = 1.0; // How much of this pixel the nearer ribbons leave open.

  // Nearest ribbon first, so the loop can stop once the pixel is covered.
  for (int n = 0; n < MAX_SLICES; n++) {
    int i = activeSlices - 1 - n;
    if (i < 0 || visible <= 0.0) break;

    float depthT = float(i) / float(activeSlices - 1);
    float zInv = 1.0 / ((1.0 - depthT) / zFar + depthT / zNear);
    float zLin = mix(zFar, zNear, depthT);
    float zF = mix(zInv, zLin, 0.24);

    // Quick bounding cull: highest possible crest for this slice in screen Y
    float yMaxWorld = 1.05 + 2.15 * ampScale;
    float zCamMin = -(yMaxWorld - camY) * sinP + zF * cosP;
    float yCamMax = (yMaxWorld - camY) * cosP + zF * sinP;
    float yScreenTopBound = 0.5 * (1.0 - (yCamMax / zCamMin) / tanHalfVfov) * H;
    if (py < yScreenTopBound - 6.0) {
      continue;
    }

    float zCam = camY * sinP + zF * cosP;
    float xw = uPx * zCam;
    float zSample = zF + travel;
    float yw = ribbonHeight(xw, zSample, phase, ampScale);
    zCam = -(yw - camY) * sinP + zF * cosP;

    // The second look moves the ribbon by at most this much, so skip it when the pixel is farther away.
    float halfPx = 0.5 * H / (tanHalfVfov * zCam);
    float roughDy = py - 0.5 * H + ((yw - camY) * cosP + zF * sinP) * halfPx;
    float maxMove = 1.4 * ampScale * abs(uPx * yw * sinP) * halfPx + 6.0;
    if (roughDy < -maxMove) {
      continue;
    }
    if (roughDy > maxMove) {
      break;
    }

    xw = uPx * zCam;
    yw = ribbonHeight(xw, zSample, phase, ampScale);
    zCam = -(yw - camY) * sinP + zF * cosP;

    float yCam = (yw - camY) * cosP + zF * sinP;
    float ndcY = (yCam / zCam) / tanHalfVfov;
    float yS = 0.5 * (1.0 - ndcY) * H;

    float dy = py - yS;
    if (dy < -4.0) {
      continue;
    }

    if (abs(dy) < 5.0) {
      float xwR = uPxNext * zCam;
      float ywR = ribbonHeight(xwR, zSample, phase, ampScale);
      float zCamR = -(ywR - camY) * sinP + zF * cosP;
      float yCamR = (ywR - camY) * cosP + zF * sinP;
      float ySR = 0.5 * (1.0 - (yCamR / zCamR) / tanHalfVfov) * H;
      float dyDx = ySR - yS;
      float invNorm = inversesqrt(1.0 + dyDx * dyDx);

      float dPerp = abs(dy) * invNorm;
      float halfW = (0.44 + 0.46 * pow(depthT, 1.15)) * wScale;
      float aa = 0.72;
      float stroke = 1.0 - smoothstep(halfW - aa, halfW + aa, dPerp);

      float baseLum = 0.03 + 0.90 * pow(depthT, 1.55);
      float crestBoost = clamp((yw - 0.8) * 0.10, 0.0, 0.16);
      float lum = clamp(baseLum + crestBoost * (0.4 + 0.6 * depthT), 0.0, 0.96) * contrastScale;

      col += visible * lum * stroke;
      visible *= 1.0 - stroke;
    }

    visible *= 1.0 - smoothstep(-0.65, 0.65, dy);
  }

  float linear = col * u_opacity;
  float srgb = pow(clamp(linear, 0.0, 1.0), 1.0 / 2.2);
  fragColor = vec4(vec3(srgb), 1.0);
}
