import { TopoEngine } from "../shared/engine.js";
import { MinimalOverlay } from "../shared/overlays.js";

const SCENE_THUMBS = {
  "cartographic-drift": `<svg viewBox="0 0 160 64" width="100%" height="100%"><path d="M-5 44 Q 35 12, 75 34 T 165 24" fill="none" stroke="#f2f2f0" stroke-width="1.2"/><path d="M-5 56 Q 38 24, 80 46 T 165 36" fill="none" stroke="#6d7076" stroke-width="0.9"/><path d="M18 14 Q 55 -4, 92 16 T 165 8" fill="none" stroke="#6d7076" stroke-width="0.9"/><ellipse cx="115" cy="40" rx="22" ry="12" fill="none" stroke="#f2f2f0" stroke-width="1.1"/></svg>`,
  "elevation-horizon": `<svg viewBox="0 0 160 64" width="100%" height="100%"><path d="M0 24 Q 40 16, 80 22 T 160 20" fill="none" stroke="#5b5e64" stroke-width="0.8"/><path d="M0 32 Q 40 26, 80 30 T 160 28" fill="none" stroke="#9ea2aa" stroke-width="0.9"/><path d="M0 42 Q 44 34, 88 40 T 160 38" fill="none" stroke="#d9dad8" stroke-width="1.1"/><path d="M0 54 Q 52 44, 102 52 T 160 48" fill="none" stroke="#f2f2f0" stroke-width="1.3"/></svg>`,
  "scanning-ribbons": `<svg viewBox="0 0 160 64" width="100%" height="100%"><path d="M0 22 C 30 14, 58 26, 92 18 S 135 26, 160 20" fill="none" stroke="#55585e" stroke-width="0.8"/><path d="M0 30 C 32 22, 60 34, 94 26 S 136 34, 160 28" fill="none" stroke="#858990" stroke-width="0.9"/><path d="M0 38 C 34 30, 62 42, 96 34 S 138 42, 160 36" fill="none" stroke="#b9bcc2" stroke-width="1.0"/><path d="M0 47 C 36 39, 64 51, 98 43 S 140 50, 160 45" fill="none" stroke="#f2f2f0" stroke-width="1.2"/></svg>`,
  "silken-interference": `<svg viewBox="0 0 160 64" width="100%" height="100%"><path d="M0 10 C 40 22, 52 46, 88 54" fill="none" stroke="#666970" stroke-width="0.8"/><path d="M12 6 C 52 20, 64 46, 100 58" fill="none" stroke="#c8cacd" stroke-width="1.0"/><path d="M24 4 C 64 18, 76 46, 112 60" fill="none" stroke="#f2f2f0" stroke-width="1.1"/><path d="M36 2 C 76 16, 88 46, 124 62" fill="none" stroke="#888b92" stroke-width="0.8"/></svg>`,
  "shoreline": `<svg viewBox="0 0 160 64" width="100%" height="100%"><path d="M0 20 Q 18 14, 30 0" fill="none" stroke="#6d7076" stroke-width="0.8"/><path d="M0 40 C 26 34, 38 12, 72 0" fill="none" stroke="#9ea2aa" stroke-width="1.0"/><path d="M0 45 C 30 38, 42 16, 82 0" fill="none" stroke="#9ea2aa" stroke-width="1.0"/><path d="M8 64 C 34 48, 52 24, 118 0" fill="none" stroke="#6d7076" stroke-width="0.8"/><path d="M34 64 C 50 48, 70 30, 160 2" fill="none" stroke="#6d7076" stroke-width="0.8"/><path d="M58 64 C 66 48, 88 38, 160 14" fill="none" stroke="#f2f2f0" stroke-width="1.4"/><path d="M72 64 C 80 52, 100 44, 160 24" fill="none" stroke="#4b4e54" stroke-width="0.8"/><path d="M92 64 C 102 56, 122 50, 160 36" fill="none" stroke="#4b4e54" stroke-width="0.8"/><path d="M120 64 C 130 59, 144 56, 160 50" fill="none" stroke="#4b4e54" stroke-width="0.8"/></svg>`,
  "low-sun": `<svg viewBox="0 0 160 64" width="100%" height="100%"><path d="M10 64 C 14 40, 22 18, 46 12" fill="none" stroke="#f2f2f0" stroke-width="1.6"/><path d="M18 64 C 22 44, 30 24, 48 18" fill="none" stroke="#f2f2f0" stroke-width="1.6"/><path d="M27 64 C 30 48, 36 32, 50 25" fill="none" stroke="#f2f2f0" stroke-width="1.5"/><path d="M46 12 C 76 6, 96 30, 88 64" fill="none" stroke="#4b4e54" stroke-width="0.8"/><path d="M48 18 C 70 14, 84 34, 76 64" fill="none" stroke="#4b4e54" stroke-width="0.8"/><path d="M50 25 C 64 22, 72 40, 64 64" fill="none" stroke="#4b4e54" stroke-width="0.8"/><path d="M108 40 C 106 26, 116 14, 130 13" fill="none" stroke="#f2f2f0" stroke-width="1.6"/><path d="M115 40 C 114 30, 121 21, 130 20" fill="none" stroke="#f2f2f0" stroke-width="1.5"/><path d="M130 13 C 148 14, 152 40, 134 50 C 122 54, 110 50, 108 40" fill="none" stroke="#4b4e54" stroke-width="0.8"/><path d="M130 20 C 141 22, 143 38, 131 43 C 123 45, 116 44, 115 40" fill="none" stroke="#4b4e54" stroke-width="0.8"/></svg>`,
  "rain-on-still-water": `<svg viewBox="0 0 160 64" width="100%" height="100%"><path d="M0 8 Q 80 2, 160 9" fill="none" stroke="#4b4e54" stroke-width="0.8"/><path d="M0 15 C 50 10, 90 7, 160 16" fill="none" stroke="#4b4e54" stroke-width="0.8"/><path d="M0 24 C 24 20, 40 14, 74 13 S 130 14, 160 24" fill="none" stroke="#6d7076" stroke-width="0.8"/><ellipse cx="52" cy="40" rx="8" ry="3" fill="none" stroke="#f2f2f0" stroke-width="1.1"/><ellipse cx="52" cy="40" rx="18" ry="7" fill="none" stroke="#f2f2f0" stroke-width="1.3"/><ellipse cx="108" cy="32" rx="6" ry="2.2" fill="none" stroke="#f2f2f0" stroke-width="1.1"/><ellipse cx="108" cy="32" rx="14" ry="5.4" fill="none" stroke="#9ea2aa" stroke-width="1.0"/><path d="M22 41 C 22 24, 60 24, 78 27 C 96 18, 136 20, 134 34 C 132 44, 104 42, 88 44 C 76 58, 24 60, 22 41 Z" fill="none" stroke="#9ea2aa" stroke-width="1.0"/><path d="M8 50 C 4 20, 60 18, 80 20 C 100 12, 152 14, 148 38 C 146 52, 112 50, 98 53 C 90 58, 86 62, 84 64" fill="none" stroke="#6d7076" stroke-width="0.8"/></svg>`,
  "moon-over-water": `<svg viewBox="0 0 160 64" width="100%" height="100%"><ellipse cx="112" cy="20" rx="14" ry="14" fill="none" stroke="#9ea2aa" stroke-width="1.0"/><path d="M104 9 H 120 M100 14 H 124 M99 19 H 125 M99 24 H 125 M102 29 H 122" fill="none" stroke="#f2f2f0" stroke-width="1.0"/><path d="M0 42 H 160" fill="none" stroke="#6d7076" stroke-width="0.8"/><path d="M0 47 H 160 M0 53 H 160 M0 60 H 160" fill="none" stroke="#4b4e54" stroke-width="0.7"/><path d="M106 42 H 118 M104 47 H 115 M108 53 H 124 M98 53 H 103 M102 60 H 120" fill="none" stroke="#f2f2f0" stroke-width="1.3"/></svg>`
};

const FALLBACK_STATE = {
  hotkeyRegistered: true,
  hotkeyLabel: "Ctrl+Shift+Alt+S",
  version: "0.0.0",
  displays: [
    {
      deviceName: "\\\\.\\DISPLAY1",
      monitorKey: "DISPLAY1_MOCK",
      index: 1,
      friendlyName: "Primary Display",
      isPrimary: true,
      x: 0,
      y: 0,
      width: 2560,
      height: 1440,
      refreshHz: 75,
      state: "active",
      idleSeconds: 0,
      timeoutSeconds: 300,
      blockReason: null
    },
    {
      deviceName: "\\\\.\\DISPLAY2",
      monitorKey: "DISPLAY2_MOCK",
      index: 2,
      friendlyName: "Side Monitor",
      isPrimary: false,
      x: 2560,
      y: 180,
      width: 1920,
      height: 1080,
      refreshHz: 60,
      state: "idle",
      idleSeconds: 42,
      timeoutSeconds: 180,
      blockReason: null
    }
  ],
  scenes: [
    {
      id: "cartographic-drift",
      name: "Cartographic Drift",
      description: "Top-down architectural contour lines with bold index elevations over drifting wave topography.",
      defaultRenderScale: 1.0,
      parameters: [
        { key: "speed", label: "Drift speed", min: 0, max: 1, step: 0.02, default: 0.35 },
        { key: "density", label: "Contour density", min: 0.1, max: 1, step: 0.02, default: 0.55 },
        { key: "lineWeight", label: "Line weight", min: 0.1, max: 1, step: 0.02, default: 0.50 },
        { key: "amplitude", label: "Wave warp", min: 0, max: 1, step: 0.02, default: 0.55 },
        { key: "contrast", label: "Line contrast", min: 0.2, max: 1, step: 0.02, default: 0.85 }
      ]
    },
    {
      id: "elevation-horizon",
      name: "Elevation Horizon",
      description: "Low-angle 3D perspective over undulating wave ridges sliced by crisp elevation contours.",
      defaultRenderScale: 0.67,
      parameters: [
        { key: "speed", label: "Glide speed", min: 0, max: 1, step: 0.02, default: 0.40 },
        { key: "density", label: "Contour density", min: 0.1, max: 1, step: 0.02, default: 0.55 },
        { key: "lineWeight", label: "Line weight", min: 0.1, max: 1, step: 0.02, default: 0.50 },
        { key: "amplitude", label: "Wave height", min: 0.1, max: 1, step: 0.02, default: 0.55 },
        { key: "contrast", label: "Line contrast", min: 0.2, max: 1, step: 0.02, default: 0.88 }
      ]
    },
    {
      id: "scanning-ribbons",
      name: "Scanning Ribbons",
      description: "Back-to-front occluded parallel wave ridgelines rolling smoothly across the display.",
      defaultRenderScale: 0.67,
      parameters: [
        { key: "speed", label: "Wave speed", min: 0, max: 1, step: 0.02, default: 0.42 },
        { key: "density", label: "Ribbon count", min: 0.1, max: 1, step: 0.02, default: 0.65 },
        { key: "lineWeight", label: "Line weight", min: 0.1, max: 1, step: 0.02, default: 0.50 },
        { key: "amplitude", label: "Wave height", min: 0.1, max: 1, step: 0.02, default: 0.55 },
        { key: "contrast", label: "Line contrast", min: 0.2, max: 1, step: 0.02, default: 0.88 }
      ]
    },
    {
      id: "silken-interference",
      name: "Silken Interference",
      description: "Dense dual-warped wave contours where steep slopes illuminate into bright flowing ribbons.",
      defaultRenderScale: 1.0,
      parameters: [
        { key: "speed", label: "Flow speed", min: 0, max: 1, step: 0.02, default: 0.35 },
        { key: "density", label: "Line density", min: 0.1, max: 1, step: 0.02, default: 0.60 },
        { key: "lineWeight", label: "Line weight", min: 0.1, max: 1, step: 0.02, default: 0.50 },
        { key: "amplitude", label: "Wave warp", min: 0, max: 1, step: 0.02, default: 0.55 },
        { key: "contrast", label: "Ribbon contrast", min: 0.2, max: 1, step: 0.02, default: 0.85 }
      ]
    }
  ],
  config: {
    startWithWindows: false,
    startMinimizedToTray: true,
    fadeInMs: 600,
    fadeOutMs: 180,
    globalPaused: false,
    hotkeyEnabled: true,
    targetFps: 30,
    renderScale: 0.0,
    guards: {
      pauseOnFullscreenApp: true,
      pauseOnMediaPlaying: true,
      pauseOnPresentation: true,
      pauseOnActiveCall: true,
      pauseOnScreenShare: true
    },
    monitors: {
      "DISPLAY1_MOCK": {
        enabled: true,
        timeoutSeconds: 300,
        useSecondsUnit: false,
        sceneId: "cartographic-drift",
        overlay: { mode: "digital-calendar", position: "bottom-left", use24Hour: true, showSeconds: false, pixelDrift: true },
        sceneParams: {}
      },
      "DISPLAY2_MOCK": {
        enabled: true,
        timeoutSeconds: 180,
        useSecondsUnit: false,
        sceneId: "scanning-ribbons",
        overlay: { mode: "analog", position: "center", use24Hour: true, showSeconds: false, pixelDrift: true },
        sceneParams: {}
      }
    }
  }
};

const previewCanvas = document.getElementById("preview-canvas");
const previewOverlayEl = document.getElementById("preview-overlay");
const engine = new TopoEngine(previewCanvas, "../scenes");
const previewOverlay = new MinimalOverlay(previewOverlayEl, { compact: true });

// The Mac and Linux apps set calmPlatform. Their wording sits next to the Windows text in index.html.
const platform = window.calmPlatform || "windows";
if (platform !== "windows") {
  for (const el of document.querySelectorAll(`[data-${platform}]`)) el.textContent = el.dataset[platform];
  for (const el of document.querySelectorAll("[data-windows-only]")) el.hidden = true;
}

let appState = null;
let selectedKey = null;
let updateAvailable = false;
let lastRenderedSceneKey = "";

function sendToHost(payload) {
  if (window.chrome && window.chrome.webview) {
    window.chrome.webview.postMessage(payload);
  }
}

function getKey(d) {
  return d.monitorKey || d.deviceName;
}

function getSelectedMonitor() {
  if (!appState || !appState.displays.length) return null;
  return appState.displays.find((d) => getKey(d) === selectedKey) || appState.displays[0];
}

function getMonitorConfig(monitorKey) {
  if (!appState.config.monitors[monitorKey]) {
    appState.config.monitors[monitorKey] = {
      enabled: true,
      timeoutSeconds: 300,
      useSecondsUnit: false,
      sceneId: "cartographic-drift",
      overlay: { mode: "digital-calendar", position: "bottom-left", use24Hour: true, showSeconds: false, pixelDrift: true },
      sceneParams: {}
    };
  }
  return appState.config.monitors[monitorKey];
}

function getResolvedSceneParams(monCfg, sceneId) {
  const scene = appState.scenes.find((s) => s.id === sceneId) || appState.scenes[0];
  const saved = (monCfg.sceneParams && monCfg.sceneParams[sceneId]) || {};
  const resolved = {};
  if (scene) {
    for (const p of scene.parameters) {
      resolved[p.key] = typeof saved[p.key] === "number" ? saved[p.key] : p.default;
    }
  }
  return resolved;
}

function formatStateLabel(d) {
  if (d.state === "sleeping") return "Sleeping";
  if (d.state === "disabled") return "Disabled";
  if (d.state === "paused") return "Paused";
  if (d.state === "blocked") return d.blockReason || "Kept awake";
  if (d.state === "idle") return `Idle ${d.idleSeconds}s`;
  return "Active";
}

function renderAll() {
  if (!appState) return;
  const mon = getSelectedMonitor();
  if (!mon) return;
  selectedKey = getKey(mon);
  document.getElementById("about-version").textContent = appState.version;
  if (appState.notice) document.getElementById("mon-enabled-hint").textContent = appState.notice;

  const monCfg = getMonitorConfig(selectedKey);
  updateStatusChrome();
  renderMonitors(mon);
  renderDisplayInspector(mon, monCfg);
  renderSceneInspector(monCfg);
  renderGuardsAndGeneral();
  syncLivePreview(mon, monCfg);
}

function applyStatusUpdate(payload) {
  if (!appState || !payload) return;
  if (Array.isArray(payload.displays)) {
    appState.displays = payload.displays;
  }
  if (typeof payload.globalPaused === "boolean") {
    appState.config.globalPaused = payload.globalPaused;
  }
  if (typeof payload.startWithWindows === "boolean") {
    appState.config.startWithWindows = payload.startWithWindows;
    document.getElementById("gen-startup").checked = payload.startWithWindows;
  }
  if (typeof payload.hotkeyRegistered === "boolean") {
    appState.hotkeyRegistered = payload.hotkeyRegistered;
  }
  if (typeof payload.hotkeyLabel === "string") {
    appState.hotkeyLabel = payload.hotkeyLabel;
  }

  updateStatusChrome();

  // Patch existing status pills in place so active slider drags and inputs never lose focus.
  for (const d of appState.displays) {
    const key = getKey(d);
    const pill = document.querySelector(`.mon-row[data-monitor-key="${CSS.escape(key)}"] .status-pill`);
    if (pill) {
      pill.dataset.state = d.state;
      pill.textContent = formatStateLabel(d);
    }
  }

  const mon = getSelectedMonitor();
  if (mon) {
    const badge = document.getElementById("selected-display-badge");
    badge.dataset.state = mon.state;
    badge.textContent = formatStateLabel(mon);
  }
}

function updateStatusChrome() {
  const sleepingCount = appState.displays.filter((d) => d.state === "sleeping").length;
  const pauseBtn = document.getElementById("btn-pause");
  pauseBtn.classList.toggle("is-active", appState.config.globalPaused);
  pauseBtn.textContent = appState.config.globalPaused ? "Resume all" : "Pause all";

  const statusText = appState.config.globalPaused
    ? "All screensavers paused"
    : sleepingCount > 0
      ? `${sleepingCount} of ${appState.displays.length} sleeping`
      : `${appState.displays.length} display${appState.displays.length === 1 ? "" : "s"}, running in ${platform === "mac" ? "the menu bar" : "tray"}`;
  document.getElementById("global-status-text").textContent = statusText;

  const hotkeyLabel = appState.hotkeyLabel || "Ctrl+Shift+Alt+S";
  document.getElementById("gen-hotkey-label").textContent = `Global shortcut (${hotkeyLabel})`;
  const showWarn = Boolean(appState.config.hotkeyEnabled) && appState.hotkeyRegistered === false;
  document.getElementById("gen-hotkey-warn").hidden = !showWarn;
}

function renderMonitors(selectedMon) {
  const stage = document.getElementById("monitor-stage");
  const list = document.getElementById("monitor-list");
  const displays = appState.displays;

  let minX = Infinity, minY = Infinity, maxX = -Infinity, maxY = -Infinity;
  for (const d of displays) {
    minX = Math.min(minX, d.x);
    minY = Math.min(minY, d.y);
    maxX = Math.max(maxX, d.x + d.width);
    maxY = Math.max(maxY, d.y + d.height);
  }
  const spanW = Math.max(1, maxX - minX);
  const spanH = Math.max(1, maxY - minY);
  const pad = 12;
  const boxW = stage.clientWidth || 320;
  const boxH = stage.clientHeight || 108;
  const scale = Math.min((boxW - pad * 2) / spanW, (boxH - pad * 2) / spanH);
  const offsetX = (boxW - spanW * scale) * 0.5;
  const offsetY = (boxH - spanH * scale) * 0.5;

  stage.innerHTML = "";
  list.innerHTML = "";

  for (const d of displays) {
    const key = getKey(d);
    const isSel = key === getKey(selectedMon);
    const tile = document.createElement("button");
    tile.type = "button";
    tile.className = `stage-mon${isSel ? " is-selected" : ""}`;
    tile.style.left = `${(offsetX + (d.x - minX) * scale).toFixed(1)}px`;
    tile.style.top = `${(offsetY + (d.y - minY) * scale).toFixed(1)}px`;
    tile.style.width = `${Math.max(36, d.width * scale - 2).toFixed(1)}px`;
    tile.style.height = `${Math.max(24, d.height * scale - 2).toFixed(1)}px`;
    tile.innerHTML = `<span class="stage-mon-num">${d.index}</span><span class="stage-mon-res">${d.width}x${d.height}</span>`;
    tile.addEventListener("click", () => {
      selectedKey = key;
      renderAll();
    });
    stage.appendChild(tile);

    const row = document.createElement("button");
    row.type = "button";
    row.className = `mon-row${isSel ? " is-selected" : ""}`;
    row.dataset.monitorKey = key;
    row.innerHTML = `
      <div>
        <div class="mon-row-title">Monitor ${d.index}, ${escapeHtml(d.friendlyName)}</div>
        <div class="mon-row-sub">${d.width} x ${d.height}, ${d.refreshHz} Hz${d.isPrimary ? ", Primary" : ""}</div>
      </div>
      <span class="status-pill" data-state="${d.state}">${escapeHtml(formatStateLabel(d))}</span>
    `;
    row.addEventListener("click", () => {
      selectedKey = key;
      renderAll();
    });
    list.appendChild(row);
  }
}

function renderDisplayInspector(mon, monCfg) {
  document.getElementById("selected-display-name").textContent = `Monitor ${mon.index}, ${mon.friendlyName}`;
  document.getElementById("selected-display-meta").textContent =
    `${mon.width} x ${mon.height}, ${mon.refreshHz} Hz${mon.isPrimary ? ", Primary" : ""}`;

  const pill = document.getElementById("selected-display-badge");
  pill.dataset.state = mon.state;
  pill.textContent = formatStateLabel(mon);

  document.getElementById("chk-mon-enabled").checked = monCfg.enabled;

  const useSec = Boolean(monCfg.useSecondsUnit);
  const numEl = document.getElementById("num-timeout");
  numEl.min = useSec ? "5" : "1";
  numEl.max = useSec ? "14400" : "240";
  if (document.activeElement !== numEl) {
    numEl.value = useSec
      ? String(monCfg.timeoutSeconds)
      : String(Math.max(1, Math.round(monCfg.timeoutSeconds / 60)));
  }
  document.getElementById("unit-min").classList.toggle("is-active", !useSec);
  document.getElementById("unit-sec").classList.toggle("is-active", useSec);

  const mode = monCfg.overlay?.mode || "none";
  for (const btn of document.querySelectorAll("#overlay-mode-seg .seg-btn")) {
    btn.classList.toggle("is-active", btn.dataset.mode === mode);
  }

  const details = document.getElementById("overlay-details");
  details.classList.toggle("is-hidden", mode === "none");

  const pos = monCfg.overlay?.position || "bottom-left";
  for (const btn of document.querySelectorAll("#overlay-pos-seg .seg-btn")) {
    btn.classList.toggle("is-active", btn.dataset.pos === pos);
  }

  document.getElementById("row-24h").style.display = mode === "digital-calendar" ? "flex" : "none";
  document.getElementById("chk-24h").checked = monCfg.overlay?.use24Hour !== false;
  document.getElementById("chk-seconds").checked = Boolean(monCfg.overlay?.showSeconds);
  document.getElementById("chk-drift").checked = monCfg.overlay?.pixelDrift !== false;
}

function renderSceneInspector(monCfg) {
  const grid = document.getElementById("scene-grid");
  grid.innerHTML = "";
  for (const s of appState.scenes) {
    const card = document.createElement("button");
    card.type = "button";
    card.className = `scene-card${s.id === monCfg.sceneId ? " is-selected" : ""}`;
    card.innerHTML = `
      <div class="scene-thumb">${SCENE_THUMBS[s.id] || ""}</div>
      <div class="scene-title">${escapeHtml(s.name)}</div>
      <div class="scene-desc">${escapeHtml(s.description)}</div>
    `;
    card.addEventListener("click", () => {
      monCfg.sceneId = s.id;
      pushMonitorConfig();
      renderAll();
    });
    grid.appendChild(card);
  }

  const activeScene = appState.scenes.find((s) => s.id === monCfg.sceneId) || appState.scenes[0];
  const paramsWrap = document.getElementById("scene-params");
  paramsWrap.innerHTML = "";
  if (!activeScene) return;

  const resolved = getResolvedSceneParams(monCfg, activeScene.id);
  for (const spec of activeScene.parameters) {
    const val = resolved[spec.key];
    const row = document.createElement("div");
    row.className = "param-item";
    row.innerHTML = `
      <div class="param-head">
        <span>${escapeHtml(spec.label)}</span>
        <span class="param-val">${Math.round(val * 100)}%</span>
      </div>
      <input type="range" class="range-slider" min="${spec.min}" max="${spec.max}" step="${spec.step}" value="${val}" />
    `;
    const slider = row.querySelector("input");
    const valLabel = row.querySelector(".param-val");
    slider.addEventListener("input", () => {
      const num = parseFloat(slider.value);
      valLabel.textContent = `${Math.round(num * 100)}%`;
      if (!monCfg.sceneParams) monCfg.sceneParams = {};
      if (!monCfg.sceneParams[activeScene.id]) monCfg.sceneParams[activeScene.id] = {};
      monCfg.sceneParams[activeScene.id][spec.key] = num;
      engine.updateParams(getResolvedSceneParams(monCfg, activeScene.id));
    });
    slider.addEventListener("change", () => {
      pushMonitorConfig();
    });
    paramsWrap.appendChild(row);
  }
}

function renderGuardsAndGeneral() {
  const g = appState.config.guards;
  document.getElementById("guard-fullscreen").checked = g.pauseOnFullscreenApp;
  document.getElementById("guard-media").checked = g.pauseOnMediaPlaying;
  document.getElementById("guard-presentation").checked = g.pauseOnPresentation;
  document.getElementById("guard-call").checked = g.pauseOnActiveCall;
  document.getElementById("guard-screenshare").checked = g.pauseOnScreenShare;

  document.getElementById("gen-startup").checked = appState.config.startWithWindows;
  document.getElementById("gen-minimized").checked = appState.config.startMinimizedToTray;
  document.getElementById("gen-hotkey").checked = appState.config.hotkeyEnabled;

  const fps = typeof appState.config.targetFps === "number" ? appState.config.targetFps : 30;
  for (const btn of document.querySelectorAll("#fps-seg .seg-btn")) {
    btn.classList.toggle("is-active", Number(btn.dataset.fps) === fps);
  }

  const rs = typeof appState.config.renderScale === "number" ? appState.config.renderScale : 0;
  for (const btn of document.querySelectorAll("#scale-seg .seg-btn")) {
    btn.classList.toggle("is-active", Math.abs(Number(btn.dataset.scale) - rs) < 0.05);
  }

  const fade = appState.config.fadeInMs;
  const pace = fade <= 300 ? "fast" : fade >= 950 ? "slow" : "calm";
  for (const btn of document.querySelectorAll("#fade-pace-seg .seg-btn")) {
    btn.classList.toggle("is-active", btn.dataset.pace === pace);
  }
}

async function syncLivePreview(mon, monCfg) {
  const scene = appState.scenes.find((s) => s.id === monCfg.sceneId) || appState.scenes[0];
  const sceneName = scene ? scene.name : monCfg.sceneId;
  document.getElementById("preview-caption").textContent = `Monitor ${mon.index}, ${sceneName}`;

  const resolved = getResolvedSceneParams(monCfg, monCfg.sceneId);
  const overlayKey = JSON.stringify(monCfg.overlay || {});
  const sceneKey = `${monCfg.sceneId}:${overlayKey}`;

  engine.setPerformance({
    targetFps: typeof appState.config.targetFps === "number" ? appState.config.targetFps : 30,
    renderScale: typeof appState.config.renderScale === "number" ? appState.config.renderScale : 0
  });
  await engine.setScene(monCfg.sceneId, resolved, scene?.defaultRenderScale ?? null);
  engine.resume();

  if (sceneKey !== lastRenderedSceneKey) {
    lastRenderedSceneKey = sceneKey;
    previewOverlay.setConfig(monCfg.overlay || { mode: "none" });
  }
}

function pushMonitorConfig() {
  const mon = getSelectedMonitor();
  if (!mon) return;
  const key = getKey(mon);
  sendToHost({
    type: "updateMonitorConfig",
    monitorKey: key,
    monitorConfig: getMonitorConfig(key)
  });
}

function pushGuards() {
  sendToHost({ type: "updateGuards", guards: appState.config.guards });
}

function pushGeneral() {
  sendToHost({
    type: "updateGeneral",
    startWithWindows: appState.config.startWithWindows,
    startMinimizedToTray: appState.config.startMinimizedToTray,
    hotkeyEnabled: appState.config.hotkeyEnabled,
    fadeInMs: appState.config.fadeInMs,
    fadeOutMs: appState.config.fadeOutMs,
    targetFps: appState.config.targetFps,
    renderScale: appState.config.renderScale
  });
}

function bindEvents() {
  for (const tab of document.querySelectorAll(".tab")) {
    tab.addEventListener("click", () => {
      const target = tab.dataset.tab;
      for (const t of document.querySelectorAll(".tab")) {
        const active = t === tab;
        t.classList.toggle("is-active", active);
        t.setAttribute("aria-selected", active ? "true" : "false");
      }
      for (const p of document.querySelectorAll(".tab-panel")) {
        p.classList.toggle("is-active", p.id === `panel-${target}`);
      }
    });
  }

  for (const link of document.querySelectorAll("[data-link]")) {
    link.addEventListener("click", () => sendToHost({ type: "openLink", link: link.dataset.link }));
  }

  document.getElementById("btn-check-updates").addEventListener("click", (ev) => {
    if (updateAvailable) {
      sendToHost({ type: "openLink", link: "releases" });
      return;
    }
    ev.currentTarget.disabled = true;
    document.getElementById("update-status").textContent = "Checking...";
    sendToHost({ type: "checkForUpdates" });
  });

  document.getElementById("btn-identify").addEventListener("click", () => sendToHost({ type: "identifyDisplays" }));
  document.getElementById("btn-pause").addEventListener("click", () => {
    appState.config.globalPaused = !appState.config.globalPaused;
    sendToHost({ type: "togglePause" });
    updateStatusChrome();
  });
  document.getElementById("btn-sleep-idle").addEventListener("click", () => sendToHost({ type: "sleepIdleNow" }));
  document.getElementById("btn-refresh-displays").addEventListener("click", () => sendToHost({ type: "refreshDisplays" }));
  document.getElementById("btn-preview-full").addEventListener("click", () => {
    const mon = getSelectedMonitor();
    if (mon) sendToHost({ type: "previewDisplay", monitorKey: getKey(mon) });
  });

  document.getElementById("chk-mon-enabled").addEventListener("change", (e) => {
    const mon = getSelectedMonitor();
    if (!mon) return;
    getMonitorConfig(getKey(mon)).enabled = e.target.checked;
    pushMonitorConfig();
  });

  document.getElementById("num-timeout").addEventListener("change", (e) => {
    const mon = getSelectedMonitor();
    if (!mon) return;
    const cfg = getMonitorConfig(getKey(mon));
    const raw = parseInt(e.target.value, 10);
    const val = Number.isFinite(raw) ? raw : (cfg.useSecondsUnit ? 60 : 5);
    const clampedSeconds = cfg.useSecondsUnit
      ? Math.min(14400, Math.max(5, val))
      : Math.min(14400, Math.max(60, Math.min(240, val) * 60));
    cfg.timeoutSeconds = clampedSeconds;
    e.target.value = cfg.useSecondsUnit ? String(clampedSeconds) : String(Math.round(clampedSeconds / 60));
    pushMonitorConfig();
  });

  for (const btn of document.querySelectorAll("#unit-min, #unit-sec")) {
    btn.addEventListener("click", () => {
      const mon = getSelectedMonitor();
      if (!mon) return;
      const cfg = getMonitorConfig(getKey(mon));
      cfg.useSecondsUnit = btn.dataset.unit === "seconds";
      pushMonitorConfig();
      renderDisplayInspector(mon, cfg);
    });
  }

  document.getElementById("btn-apply-timeout-all").addEventListener("click", () => {
    const mon = getSelectedMonitor();
    if (!mon) return;
    const cfg = getMonitorConfig(getKey(mon));
    for (const d of appState.displays) {
      const m = getMonitorConfig(getKey(d));
      m.timeoutSeconds = cfg.timeoutSeconds;
      m.useSecondsUnit = cfg.useSecondsUnit;
    }
    sendToHost({
      type: "applyTimeoutToAll",
      timeoutSeconds: cfg.timeoutSeconds,
      useSecondsUnit: cfg.useSecondsUnit
    });
  });

  for (const btn of document.querySelectorAll("#overlay-mode-seg .seg-btn")) {
    btn.addEventListener("click", () => {
      const mon = getSelectedMonitor();
      if (!mon) return;
      const cfg = getMonitorConfig(getKey(mon));
      cfg.overlay.mode = btn.dataset.mode;
      pushMonitorConfig();
      renderAll();
    });
  }

  for (const btn of document.querySelectorAll("#overlay-pos-seg .seg-btn")) {
    btn.addEventListener("click", () => {
      const mon = getSelectedMonitor();
      if (!mon) return;
      const cfg = getMonitorConfig(getKey(mon));
      cfg.overlay.position = btn.dataset.pos;
      pushMonitorConfig();
      renderAll();
    });
  }

  document.getElementById("chk-24h").addEventListener("change", (e) => {
    const mon = getSelectedMonitor();
    if (!mon) return;
    getMonitorConfig(getKey(mon)).overlay.use24Hour = e.target.checked;
    pushMonitorConfig();
    renderAll();
  });

  document.getElementById("chk-seconds").addEventListener("change", (e) => {
    const mon = getSelectedMonitor();
    if (!mon) return;
    getMonitorConfig(getKey(mon)).overlay.showSeconds = e.target.checked;
    pushMonitorConfig();
    renderAll();
  });

  document.getElementById("chk-drift").addEventListener("change", (e) => {
    const mon = getSelectedMonitor();
    if (!mon) return;
    getMonitorConfig(getKey(mon)).overlay.pixelDrift = e.target.checked;
    pushMonitorConfig();
    renderAll();
  });

  document.getElementById("btn-apply-style-all").addEventListener("click", () => {
    const mon = getSelectedMonitor();
    if (!mon) return;
    const src = getMonitorConfig(getKey(mon));
    sendToHost({ type: "applyStyleToAll", monitorConfig: src });
  });

  document.getElementById("btn-reset-params").addEventListener("click", () => {
    const mon = getSelectedMonitor();
    if (!mon) return;
    const cfg = getMonitorConfig(getKey(mon));
    if (cfg.sceneParams && cfg.sceneParams[cfg.sceneId]) {
      delete cfg.sceneParams[cfg.sceneId];
    }
    pushMonitorConfig();
    renderAll();
  });

  const guardBindings = [
    ["guard-fullscreen", "pauseOnFullscreenApp"],
    ["guard-media", "pauseOnMediaPlaying"],
    ["guard-presentation", "pauseOnPresentation"],
    ["guard-call", "pauseOnActiveCall"],
    ["guard-screenshare", "pauseOnScreenShare"]
  ];
  for (const [id, prop] of guardBindings) {
    document.getElementById(id).addEventListener("change", (e) => {
      appState.config.guards[prop] = e.target.checked;
      pushGuards();
    });
  }

  document.getElementById("gen-startup").addEventListener("change", (e) => {
    appState.config.startWithWindows = e.target.checked;
    pushGeneral();
  });
  document.getElementById("gen-minimized").addEventListener("change", (e) => {
    appState.config.startMinimizedToTray = e.target.checked;
    pushGeneral();
  });
  document.getElementById("gen-hotkey").addEventListener("change", (e) => {
    appState.config.hotkeyEnabled = e.target.checked;
    pushGeneral();
    updateStatusChrome();
  });

  for (const btn of document.querySelectorAll("#fps-seg .seg-btn")) {
    btn.addEventListener("click", () => {
      appState.config.targetFps = Number(btn.dataset.fps);
      pushGeneral();
      renderGuardsAndGeneral();
      const mon = getSelectedMonitor();
      if (mon) syncLivePreview(mon, getMonitorConfig(getKey(mon)));
    });
  }

  for (const btn of document.querySelectorAll("#scale-seg .seg-btn")) {
    btn.addEventListener("click", () => {
      appState.config.renderScale = Number(btn.dataset.scale);
      pushGeneral();
      renderGuardsAndGeneral();
      const mon = getSelectedMonitor();
      if (mon) syncLivePreview(mon, getMonitorConfig(getKey(mon)));
    });
  }

  for (const btn of document.querySelectorAll("#fade-pace-seg .seg-btn")) {
    btn.addEventListener("click", () => {
      const pace = btn.dataset.pace;
      if (pace === "fast") {
        appState.config.fadeInMs = 220;
        appState.config.fadeOutMs = 100;
      } else if (pace === "slow") {
        appState.config.fadeInMs = 1100;
        appState.config.fadeOutMs = 300;
      } else {
        appState.config.fadeInMs = 600;
        appState.config.fadeOutMs = 180;
      }
      pushGeneral();
      renderGuardsAndGeneral();
    });
  }
}

function showUpdateResult({ status, version }) {
  const button = document.getElementById("btn-check-updates");
  updateAvailable = status === "available";
  button.disabled = false;
  button.textContent = updateAvailable ? "Open download page" : "Check for updates";
  document.getElementById("update-status").textContent = updateAvailable
    ? `Version ${version} is available`
    : status === "current"
      ? "You have the latest version"
      : "Could not reach GitHub. Try again later.";
}

function escapeHtml(str) {
  return String(str)
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

if (window.chrome && window.chrome.webview) {
  window.chrome.webview.addEventListener("message", (ev) => {
    const msg = ev.data;
    if (!msg) return;
    if (msg.type === "state") {
      appState = msg.payload;
      renderAll();
    } else if (msg.type === "statusUpdate") {
      applyStatusUpdate(msg.payload);
    } else if (msg.type === "updateResult") {
      showUpdateResult(msg);
    } else if (msg.type === "pausePreview") {
      engine.pause();
      previewOverlay.stop();
    } else if (msg.type === "resumePreview") {
      engine.resume();
      previewOverlay.start();
    }
  });
}

bindEvents();
window.addEventListener("resize", () => {
  if (appState) renderMonitors(getSelectedMonitor());
});

if (window.chrome && window.chrome.webview) {
  sendToHost({ type: "ready" });
} else {
  appState = structuredClone(FALLBACK_STATE);
  renderAll();
}
