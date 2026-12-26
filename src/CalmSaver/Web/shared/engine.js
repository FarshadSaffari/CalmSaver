const SCENE_DEFAULT_SCALES = {
  "cartographic-drift": 1.0,
  "elevation-horizon": 0.67,
  "scanning-ribbons": 0.67,
  "silken-interference": 1.0
};

export class TopoEngine {
  constructor(canvas, scenesBaseUrl = "../scenes") {
    this.canvas = canvas;
    this.scenesBaseUrl = scenesBaseUrl.replace(/\/+$/, "");
    this.gl = canvas.getContext("webgl2", {
      antialias: false,
      alpha: false,
      depth: false,
      stencil: false,
      preserveDrawingBuffer: false
    });

    if (!this.gl) {
      throw new Error("WebGL2 is unavailable in this environment.");
    }

    this.programs = new Map();
    this.shaderSources = new Map();
    this.activeSceneId = null;
    this.activeEntry = null;
    this.vao = this.gl.createVertexArray();

    this.params = {
      speed: 0.45,
      density: 0.55,
      lineWeight: 0.5,
      contrast: 0.78,
      amplitude: 0.55
    };

    this.targetFps = 30;
    this.renderScale = 0.0; // 0 = auto per-scene default
    this.sceneDefaultScale = 1.0;

    this.simTime = Math.random() * 600.0;
    this.lastFrameMs = 0;
    this.lastRafMs = 0;
    this.frameAccumMs = 0;
    this.forceNextFrame = true;
    this.running = false;
    this.resumeAfterRestore = false;
    this.contextLost = false;
    this.rafId = 0;

    this.opacity = 1.0;
    this.fadeStartOpacity = 1.0;
    this.fadeTargetOpacity = 1.0;
    this.fadeStartMs = 0;
    this.fadeDurationMs = 0;

    this._onResize = () => this.resize();
    this._onContextLost = (e) => {
      e.preventDefault();
      this.contextLost = true;
      const wasRunning = this.running;
      this.pause();
      this.resumeAfterRestore = wasRunning;
    };
    this._onContextRestored = async () => {
      this.contextLost = false;
      this.programs.clear();
      this.activeEntry = null;
      this.vao = this.gl.createVertexArray();
      if (this.activeSceneId) {
        try {
          await this.setScene(this.activeSceneId, {}, this.sceneDefaultScale);
        } catch {
          // Ignore restore race; next setScene will recover.
        }
      }
      if (this.resumeAfterRestore) {
        this.resume();
      }
    };

    window.addEventListener("resize", this._onResize);
    this.canvas.addEventListener("webglcontextlost", this._onContextLost);
    this.canvas.addEventListener("webglcontextrestored", this._onContextRestored);
    this.resize();
  }

  setPerformance({ targetFps, renderScale, sceneDefaultScale } = {}) {
    if (typeof targetFps === "number" && Number.isFinite(targetFps)) {
      this.targetFps = targetFps;
    }
    if (typeof renderScale === "number" && Number.isFinite(renderScale)) {
      this.renderScale = renderScale <= 0 ? 0.0 : Math.min(1.0, Math.max(0.4, renderScale));
    }
    if (typeof sceneDefaultScale === "number" && Number.isFinite(sceneDefaultScale)) {
      this.sceneDefaultScale = Math.min(1.0, Math.max(0.4, sceneDefaultScale));
    }
    this.resize();
  }

  resize() {
    const baseDpr = Math.min(window.devicePixelRatio || 1, 2);
    const scale = this.renderScale > 0 ? this.renderScale : this.sceneDefaultScale;
    const effectiveDpr = Math.max(0.4, baseDpr * scale);
    const rect = this.canvas.getBoundingClientRect();
    const w = Math.max(1, Math.round(rect.width * effectiveDpr));
    const h = Math.max(1, Math.round(rect.height * effectiveDpr));
    if (this.canvas.width !== w || this.canvas.height !== h) {
      this.canvas.width = w;
      this.canvas.height = h;
    }
    if (!this.contextLost) {
      this.gl.viewport(0, 0, this.canvas.width, this.canvas.height);
    }
  }

  async setScene(sceneId, params = {}, defaultScale = null) {
    this.updateParams(params);
    const resolvedDefault = typeof defaultScale === "number" && defaultScale > 0
      ? defaultScale
      : (SCENE_DEFAULT_SCALES[sceneId] ?? 1.0);
    this.setPerformance({ sceneDefaultScale: resolvedDefault });

    // Record the wanted scene before loading, so a slower, older request cannot replace it.
    this.activeSceneId = sceneId;
    if (this.contextLost) {
      return; // The restore handler loads activeSceneId.
    }
    try {
      const entry = await this.#getOrCreateProgramEntry(sceneId);
      if (this.activeSceneId === sceneId) {
        this.activeEntry = entry;
      }
    } catch (err) {
      if (this.activeSceneId === sceneId && !this.contextLost) {
        throw err;
      }
    }
  }

  updateParams(params = {}) {
    for (const key of ["speed", "density", "lineWeight", "contrast", "amplitude"]) {
      if (typeof params[key] === "number" && Number.isFinite(params[key])) {
        this.params[key] = params[key];
      }
    }
  }

  fadeIn(durationMs = 600) {
    // Randomize phase in [0, 600] per sleep cycle so float precision never degrades after long uptime.
    this.simTime = Math.random() * 600.0;
    this.opacity = 0.0;
    this.#startFade(1.0, durationMs);
    this.resume();
  }

  fadeOut(durationMs = 180) {
    this.#startFade(0.0, durationMs);
  }

  #startFade(target, durationMs) {
    this.fadeStartOpacity = this.opacity;
    this.fadeTargetOpacity = target;
    this.fadeStartMs = performance.now();
    this.fadeDurationMs = Math.max(0, durationMs);
  }

  resume() {
    if (this.contextLost) {
      this.resumeAfterRestore = true;
      return;
    }
    if (this.running) {
      return;
    }
    this.running = true;
    const now = performance.now();
    this.lastFrameMs = now;
    this.lastRafMs = now;
    this.frameAccumMs = 0;
    this.forceNextFrame = true;
    const loop = (ts) => {
      if (!this.running) {
        return;
      }
      this.#renderFrame(ts);
      this.rafId = requestAnimationFrame(loop);
    };
    this.rafId = requestAnimationFrame(loop);
  }

  pause() {
    this.running = false;
    this.resumeAfterRestore = false;
    if (this.rafId) {
      cancelAnimationFrame(this.rafId);
      this.rafId = 0;
    }
    if (!this.contextLost) {
      this.gl.clearColor(0, 0, 0, 1);
      this.gl.clear(this.gl.COLOR_BUFFER_BIT);
    }
  }

  destroy() {
    this.pause();
    window.removeEventListener("resize", this._onResize);
    this.canvas.removeEventListener("webglcontextlost", this._onContextLost);
    this.canvas.removeEventListener("webglcontextrestored", this._onContextRestored);
    if (!this.contextLost) {
      for (const entry of this.programs.values()) {
        this.gl.deleteProgram(entry.program);
      }
      if (this.vao) {
        this.gl.deleteVertexArray(this.vao);
      }
    }
    this.programs.clear();
  }

  #renderFrame(nowMs) {
    if (this.contextLost) {
      return;
    }

    if (this.targetFps > 0) {
      const stepMs = 1000.0 / this.targetFps;
      const rawDt = Math.min(100.0, Math.max(0, nowMs - this.lastRafMs));
      this.lastRafMs = nowMs;
      this.frameAccumMs += rawDt;

      if (!this.forceNextFrame && this.frameAccumMs + 1.0 < stepMs) {
        return;
      }
      this.frameAccumMs = this.forceNextFrame ? 0 : Math.min(this.frameAccumMs - stepMs, stepMs);
      this.forceNextFrame = false;
    }

    const dt = Math.min(0.1, Math.max(0, (nowMs - this.lastFrameMs) * 0.001));
    this.lastFrameMs = nowMs;
    this.simTime += dt;

    if (this.fadeDurationMs > 0) {
      const t = Math.min(1.0, (nowMs - this.fadeStartMs) / this.fadeDurationMs);
      const eased = 1.0 - Math.pow(1.0 - t, 3);
      this.opacity = this.fadeStartOpacity + (this.fadeTargetOpacity - this.fadeStartOpacity) * eased;
      if (t >= 1.0) {
        this.fadeDurationMs = 0;
      }
    } else {
      this.opacity = this.fadeTargetOpacity;
    }

    const gl = this.gl;
    if (!this.activeEntry) {
      gl.clearColor(0, 0, 0, 1);
      gl.clear(gl.COLOR_BUFFER_BIT);
      return;
    }

    this.resize();
    const { program, uniforms } = this.activeEntry;
    gl.useProgram(program);
    gl.bindVertexArray(this.vao);

    if (uniforms.u_resolution !== null) gl.uniform2f(uniforms.u_resolution, this.canvas.width, this.canvas.height);
    if (uniforms.u_time !== null) gl.uniform1f(uniforms.u_time, this.simTime);
    if (uniforms.u_speed !== null) gl.uniform1f(uniforms.u_speed, this.params.speed);
    if (uniforms.u_density !== null) gl.uniform1f(uniforms.u_density, this.params.density);
    if (uniforms.u_lineWeight !== null) gl.uniform1f(uniforms.u_lineWeight, this.params.lineWeight);
    if (uniforms.u_contrast !== null) gl.uniform1f(uniforms.u_contrast, this.params.contrast);
    if (uniforms.u_amplitude !== null) gl.uniform1f(uniforms.u_amplitude, this.params.amplitude);
    if (uniforms.u_opacity !== null) gl.uniform1f(uniforms.u_opacity, this.opacity);

    gl.drawArrays(gl.TRIANGLES, 0, 3);
  }

  async #getOrCreateProgramEntry(sceneId) {
    if (this.programs.has(sceneId)) {
      return this.programs.get(sceneId);
    }

    let fragSrc = this.shaderSources.get(sceneId);
    if (!fragSrc) {
      const resp = await fetch(`${this.scenesBaseUrl}/${encodeURIComponent(sceneId)}/shader.glsl`);
      if (!resp.ok) {
        throw new Error(`Failed to load shader for scene '${sceneId}': HTTP ${resp.status}`);
      }
      fragSrc = await resp.text();
      this.shaderSources.set(sceneId, fragSrc);
    }

    const vertSrc = `#version 300 es
precision highp float;
const vec2 POS[3] = vec2[3](vec2(-1.0, -1.0), vec2(3.0, -1.0), vec2(-1.0, 3.0));
out vec2 v_uv;
void main() {
  vec2 p = POS[gl_VertexID];
  v_uv = p * 0.5 + 0.5;
  gl_Position = vec4(p, 0.0, 1.0);
}`;

    const gl = this.gl;
    const vs = this.#compileShader(gl.VERTEX_SHADER, vertSrc, `${sceneId}:vertex`);
    const fs = this.#compileShader(gl.FRAGMENT_SHADER, fragSrc, `${sceneId}:fragment`);
    const prog = gl.createProgram();
    gl.attachShader(prog, vs);
    gl.attachShader(prog, fs);
    gl.linkProgram(prog);
    gl.deleteShader(vs);
    gl.deleteShader(fs);

    if (!gl.getProgramParameter(prog, gl.LINK_STATUS)) {
      const log = gl.getProgramInfoLog(prog);
      gl.deleteProgram(prog);
      throw new Error(`Shader link error (${sceneId}): ${log}`);
    }

    const uniforms = {
      u_resolution: gl.getUniformLocation(prog, "u_resolution"),
      u_time: gl.getUniformLocation(prog, "u_time"),
      u_speed: gl.getUniformLocation(prog, "u_speed"),
      u_density: gl.getUniformLocation(prog, "u_density"),
      u_lineWeight: gl.getUniformLocation(prog, "u_lineWeight"),
      u_contrast: gl.getUniformLocation(prog, "u_contrast"),
      u_amplitude: gl.getUniformLocation(prog, "u_amplitude"),
      u_opacity: gl.getUniformLocation(prog, "u_opacity")
    };

    const entry = { program: prog, uniforms };
    this.programs.set(sceneId, entry);
    return entry;
  }

  #compileShader(type, src, label) {
    const gl = this.gl;
    const shader = gl.createShader(type);
    gl.shaderSource(shader, src);
    gl.compileShader(shader);
    if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS)) {
      const log = gl.getShaderInfoLog(shader);
      gl.deleteShader(shader);
      throw new Error(`Shader compile error (${label}): ${log}`);
    }
    return shader;
  }
}
