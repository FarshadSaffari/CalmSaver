import { TopoEngine } from "./shared/engine.js";
import { MinimalOverlay } from "./shared/overlays.js";

const SETTINGS_KEY = "settings";
const LAST_SCENE_KEY = "lastScene";
const FADE_MS = 500;
// These take about 10 times more GPU time than the others, so they only run when chosen.
const HEAVY_SCENES = ["elevation-horizon", "scanning-ribbons"];

const form = document.getElementById("settings");
const fields = form.elements;
const randomScenes = [...fields.scene.options]
  .map((option) => option.value)
  .filter((id) => id !== "random" && !HEAVY_SCENES.includes(id));

const defaults = {
  scene: "random",
  clock: "digital-calendar",
  position: "bottom-left",
  use24Hour: !new Intl.DateTimeFormat(undefined, { hour: "numeric" }).resolvedOptions().hour12,
  showSeconds: false
};

function readSavedSettings() {
  try {
    return JSON.parse(localStorage.getItem(SETTINGS_KEY)) ?? {};
  } catch {
    return {}; // Unreadable settings: start from the defaults.
  }
}

function fillForm(settings) {
  for (const name of ["scene", "clock", "position"]) {
    fields[name].value = settings[name];
    if (!fields[name].value) fields[name].value = defaults[name]; // A saved option that no longer exists.
  }
  fields.use24Hour.checked = Boolean(settings.use24Hour);
  fields.showSeconds.checked = Boolean(settings.showSeconds);
}

function readForm() {
  return {
    scene: fields.scene.value,
    clock: fields.clock.value,
    position: fields.position.value,
    use24Hour: fields.use24Hour.checked,
    showSeconds: fields.showSeconds.checked
  };
}

function pickScene(choice) {
  if (choice !== "random") return choice;
  const last = localStorage.getItem(LAST_SCENE_KEY);
  const others = randomScenes.filter((id) => id !== last);
  return others[Math.floor(Math.random() * others.length)];
}

async function showScene(engine, id) {
  const response = await fetch(`scenes/${id}/manifest.json`);
  const scene = await response.json();
  const params = Object.fromEntries(scene.parameters.map((p) => [p.key, p.default]));
  if (matchMedia("(prefers-reduced-motion: reduce)").matches) params.speed = 0;
  await engine.setScene(id, params, scene.defaultRenderScale);
  localStorage.setItem(LAST_SCENE_KEY, id);
}

function showClock(overlay, settings) {
  overlay.setConfig({ ...settings, mode: settings.clock, pixelDrift: false });
}

fillForm({ ...defaults, ...readSavedSettings() });
const overlay = new MinimalOverlay(document.getElementById("overlay"));
showClock(overlay, readForm());

// Without WebGL2 the constructor throws, and the clock stays on black.
const engine = new TopoEngine(document.getElementById("scene"), "scenes");

form.addEventListener("change", (event) => {
  const settings = readForm();
  localStorage.setItem(SETTINGS_KEY, JSON.stringify(settings));
  showClock(overlay, settings);
  if (event.target === fields.scene) showScene(engine, pickScene(settings.scene)).catch(console.error);
});
form.addEventListener("submit", (event) => event.preventDefault());

await showScene(engine, pickScene(fields.scene.value));
engine.fadeIn(FADE_MS);
