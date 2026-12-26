"""Rules without any desktop code, so they can be tested anywhere."""

from __future__ import annotations

import json
import os
import re
from dataclasses import dataclass, field
from pathlib import Path

SCENE_ORDER = [
    "cartographic-drift", "elevation-horizon", "scanning-ribbons", "silken-interference",
    "shoreline", "low-sun", "rain-on-still-water", "moon-over-water",
]
MIN_VISIBLE_SHARE = 0.10  # A smaller visible part of a window counts as covered.
MIN_TITLE_LENGTH = 4


@dataclass(frozen=True)
class Rect:
    x: int
    y: int
    width: int
    height: int

    def contains(self, x: float, y: float) -> bool:
        return self.x <= x < self.x + self.width and self.y <= y < self.y + self.height

    def overlap(self, other: "Rect") -> int:
        width = min(self.x + self.width, other.x + other.width) - max(self.x, other.x)
        height = min(self.y + self.height, other.y + other.height) - max(self.y, other.y)
        return max(0, width) * max(0, height)


@dataclass(frozen=True)
class Display:
    key: str
    index: int
    name: str
    is_primary: bool
    rect: Rect
    refresh_hz: int


@dataclass(frozen=True)
class Window:
    """A window that is on screen now. Minimized windows and other workspaces are not listed."""
    pid: int
    app: str
    title: str
    rect: Rect
    fullscreen: bool = False


@dataclass(frozen=True)
class Player:
    """A media player that is playing now, as reported over MPRIS."""
    pid: int
    app: str
    title: str


# --- Settings -----------------------------------------------------------------------------------
# Same names and defaults as the Windows version, so both read the same config.json.

DEFAULT_GUARDS = {
    "pauseOnFullscreenApp": True, "pauseOnMediaPlaying": True, "pauseOnPresentation": True,
    "pauseOnActiveCall": True, "pauseOnScreenShare": True,
}
DEFAULT_OVERLAY = {
    "mode": "digital-calendar", "position": "bottom-left",
    "use24Hour": True, "showSeconds": False, "pixelDrift": True,
}


def _typed(raw, defaults: dict) -> dict:
    """Keeps known keys that have the right type and fills in the rest."""
    raw = raw if isinstance(raw, dict) else {}
    result = {}
    for key, default in defaults.items():
        value = raw.get(key, default)
        number = isinstance(default, (int, float)) and not isinstance(default, bool)
        fits = isinstance(value, (int, float)) and not isinstance(value, bool) if number else isinstance(value, type(default))
        result[key] = value if fits else default
    return result


def _clamp(value, low, high):
    return min(max(value, low), high)


def normalize_monitor(raw=None) -> dict:
    raw = raw if isinstance(raw, dict) else {}
    monitor = _typed(raw, {"enabled": True, "timeoutSeconds": 300, "useSecondsUnit": False, "sceneId": "cartographic-drift"})
    monitor["timeoutSeconds"] = int(_clamp(monitor["timeoutSeconds"], 5, 14400))
    monitor["sceneId"] = monitor["sceneId"].strip() or "cartographic-drift"

    overlay = _typed(raw.get("overlay"), DEFAULT_OVERLAY)
    if overlay["mode"] not in ("none", "digital-calendar", "analog"):
        overlay["mode"] = "digital-calendar"
    if overlay["position"] not in ("center", "bottom-left", "bottom-right"):
        overlay["position"] = "bottom-left"
    monitor["overlay"] = overlay

    params = raw.get("sceneParams")
    monitor["sceneParams"] = {
        scene: {key: float(_clamp(value, 0, 2)) for key, value in values.items()
                if isinstance(value, (int, float)) and not isinstance(value, bool) and value == value}
        for scene, values in (params if isinstance(params, dict) else {}).items() if isinstance(values, dict)
    }
    return monitor


def normalize_config(raw=None) -> dict:
    raw = raw if isinstance(raw, dict) else {}
    config = _typed(raw, {
        "startWithWindows": False, "startMinimizedToTray": True, "fadeInMs": 600, "fadeOutMs": 180,
        "globalPaused": False, "hotkeyEnabled": True, "targetFps": 30, "renderScale": 0.0,
    })
    config["fadeInMs"] = int(_clamp(config["fadeInMs"], 100, 3000))
    config["fadeOutMs"] = int(_clamp(config["fadeOutMs"], 50, 1500))
    config["targetFps"] = config["targetFps"] if config["targetFps"] in (0, 30, 60) else 30
    config["renderScale"] = 0.0 if config["renderScale"] <= 0 else float(_clamp(config["renderScale"], 0.5, 1.0))
    config["guards"] = _typed(raw.get("guards"), DEFAULT_GUARDS)
    monitors = raw.get("monitors")
    config["monitors"] = {
        key: normalize_monitor(value) for key, value in (monitors if isinstance(monitors, dict) else {}).items()
    }
    return config


class ConfigStore:
    def __init__(self, path: Path | None = None):
        base = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config")
        self.path = path or base / "CalmSaver" / "config.json"

    @property
    def exists(self) -> bool:
        return self.path.exists()

    def load(self) -> dict:
        try:
            return normalize_config(json.loads(self.path.read_text(encoding="utf-8")))
        except FileNotFoundError:
            return normalize_config()
        except (OSError, ValueError):
            try:  # Keep the broken file for the user, then start with defaults.
                self.path.replace(self.path.with_suffix(".json.corrupt"))
            except OSError:
                pass
            return normalize_config()

    def save(self, config: dict) -> bool:
        temporary = self.path.with_suffix(".json.tmp")
        try:
            self.path.parent.mkdir(parents=True, exist_ok=True)
            temporary.write_text(json.dumps(config, indent=2), encoding="utf-8")
            temporary.replace(self.path)
            return True
        except OSError as error:
            print(f"CalmSaver could not save its settings: {error}")
            return False


def load_scenes(folder: Path) -> list[dict]:
    """Broken scene folders are skipped, so one of them never hides the others."""
    scenes = []
    for manifest in folder.glob("*/manifest.json"):
        try:
            scene = json.loads(manifest.read_text(encoding="utf-8-sig"))
            if (manifest.parent / scene["shaderFile"]).is_file() and scene["id"] and scene["parameters"]:
                scenes.append(scene)
        except (OSError, ValueError, KeyError, TypeError):
            continue
    rank = {scene: position for position, scene in enumerate(SCENE_ORDER)}
    return sorted(scenes, key=lambda scene: (rank.get(scene["id"], len(rank)), scene["name"]))


# --- Idle tracking ------------------------------------------------------------------------------
# The same rules as src/CalmSaver/Services/IdleTracker.cs. Change both together.

@dataclass
class _State:
    last_active_ms: int
    sleeping: bool = False
    notified: bool = False
    forced: bool = False
    grace_until_ms: int = 0

    def wake(self, now_ms: int) -> None:
        self.sleeping = self.forced = False
        self.last_active_ms = now_ms


@dataclass
class IdleResult:
    to_sleep: list[Display] = field(default_factory=list)
    to_wake: list[Display] = field(default_factory=list)
    snapshots: list[dict] = field(default_factory=list)


class IdleTracker:
    MOVE_THRESHOLD = 6

    def __init__(self):
        self._states: dict[str, _State] = {}
        self._anchor = None
        self._previous_cursor = None
        self._previous_input = None

    @property
    def sleeping(self) -> set[str]:
        return {key for key, state in self._states.items() if state.sleeping}

    def _state(self, key: str, now_ms: int) -> _State:
        return self._states.setdefault(key, _State(now_ms))

    def _force(self, key: str, now_ms: int, grace_ms: int) -> None:
        state = self._state(key, now_ms)
        state.sleeping = state.forced = True
        state.grace_until_ms = now_ms + grace_ms

    def force_preview(self, key: str, now_ms: int, grace_ms: int = 450) -> None:
        self._force(key, now_ms, grace_ms)

    def force_sleep_idle(self, displays, config, active_key, now_ms: int, grace_ms: int = 900) -> None:
        """Puts every enabled display to sleep except the active one. A single display always sleeps."""
        enabled = [d for d in displays if normalize_monitor(config["monitors"].get(d.key))["enabled"]]
        for display in enabled:
            if len(enabled) == 1 or display.key != active_key:
                self._force(display.key, now_ms, grace_ms)

    def wake(self, key: str, now_ms: int) -> None:
        self._state(key, now_ms).wake(now_ms)

    def wake_all(self, now_ms: int) -> None:
        for state in self._states.values():
            state.wake(now_ms)

    def update(self, now_ms: int, displays, config: dict, cursor, cursor_key, focused_key, input_count: int,
               block_reasons: dict | None = None, whole_desk: bool = False) -> IdleResult:
        """With whole_desk, any input counts for every display (Wayland hides the pointer from apps)."""
        blocked = block_reasons or {}
        moved = delta = False
        if cursor is not None:
            anchor = self._anchor or cursor
            delta = self._previous_cursor is not None and cursor != self._previous_cursor
            # The anchor stays until the threshold is crossed, so slow movement is never lost.
            moved = max(abs(cursor[0] - anchor[0]), abs(cursor[1] - anchor[1])) > self.MOVE_THRESHOLD
            self._anchor = cursor if moved else anchor
            self._previous_cursor = cursor
        new_input = self._previous_input is not None and self._previous_input != input_count
        self._previous_input = input_count

        result = IdleResult()
        for display in displays:
            monitor = config["monitors"].get(display.key) or normalize_monitor()
            state = self._state(display.key, now_ms)
            active = (new_input if whole_desk else
                      (moved and display.key == cursor_key) or
                      (new_input and not delta and display.key == (focused_key or cursor_key)))
            if active and (not state.sleeping or now_ms >= state.grace_until_ms):
                state.wake(now_ms)

            reason = blocked.get(display.key)
            timeout = max(5, monitor["timeoutSeconds"])
            name = self._advance(state, monitor["enabled"], config["globalPaused"], reason, timeout * 1000, now_ms)

            if state.sleeping != state.notified:
                state.notified = state.sleeping
                (result.to_sleep if state.sleeping else result.to_wake).append(display)

            counting = name not in ("disabled", "paused", "blocked")
            rect = display.rect
            result.snapshots.append({
                "deviceName": display.name, "monitorKey": display.key, "index": display.index,
                "friendlyName": display.name, "isPrimary": display.is_primary,
                "x": rect.x, "y": rect.y, "width": rect.width, "height": rect.height,
                "refreshHz": display.refresh_hz, "state": name,
                "idleSeconds": max(0, (now_ms - state.last_active_ms) // 1000) if counting else 0,
                "timeoutSeconds": timeout, "blockReason": reason,
            })

        present = {display.key for display in displays}
        self._states = {key: state for key, state in self._states.items() if key in present}
        return result

    @staticmethod
    def _advance(state: _State, enabled: bool, paused: bool, reason, timeout_ms: int, now_ms: int) -> str:
        if not state.forced:
            held = "disabled" if not enabled else "paused" if paused else "blocked" if reason else None
            if held:
                state.wake(now_ms)
                return held
        if state.sleeping:
            return "sleeping"
        idle_ms = max(0, now_ms - state.last_active_ms)
        if idle_ms >= timeout_ms:
            state.sleeping = True
            state.grace_until_ms = now_ms + 600
            return "sleeping"
        return "idle" if idle_ms >= 5000 else "active"


# --- Windows and media --------------------------------------------------------------------------

def display_of(rect: Rect, displays) -> Display | None:
    best = max(displays, key=lambda display: display.rect.overlap(rect), default=None)
    return best if best and best.rect.overlap(rect) > 0 else None


def fullscreen_displays(windows, displays) -> set[str]:
    return {display.key for window in windows if window.fullscreen
            for display in [display_of(window.rect, displays)] if display}


def _visible_share(rect: Rect, covers) -> float:
    """Checks a grid of points, which is precise enough to tell a covered window from a visible one."""
    steps = 16
    points = [(rect.x + rect.width * (column + 0.5) / steps, rect.y + rect.height * (row + 0.5) / steps)
              for row in range(steps) for column in range(steps)]
    return sum(not any(cover.contains(x, y) for cover in covers) for x, y in points) / len(points)


def media_displays(players, windows, displays) -> set[str]:
    """Displays where a playing app can be seen. `windows` is ordered from front to back."""
    keys = set()
    for player in players:
        def shows_title(window):
            return len(player.title) >= MIN_TITLE_LENGTH and player.title.lower() in window.title.lower()

        own = [w for w in windows if w.pid == player.pid] \
            or [w for w in windows if player.app and player.app.lower() in w.app.lower()] \
            or [w for w in windows if shows_title(w)]
        # A browser can have several windows. The one that shows the media usually has its title.
        for window in [w for w in own if shows_title(w)] or own:
            above = [w.rect for w in windows[:windows.index(window)]]
            display = display_of(window.rect, displays)
            if display and _visible_share(window.rect, above) >= MIN_VISIBLE_SHARE:
                keys.add(display.key)
    return keys


# --- Updates ------------------------------------------------------------------------------------

def parse_version(text: str) -> tuple[int, ...] | None:
    match = re.fullmatch(r"v?(\d+)\.(\d+)\.(\d+)", text)
    return tuple(map(int, match.groups())) if match else None


def newer_version(releases, current: str) -> str | None:
    """The highest published version above `current` that has a Linux download, pre-releases included."""
    versions = [parse_version(release.get("tag_name", "")) for release in releases
                if not release.get("draft") and any("linux" in asset["name"].lower() or asset["name"].endswith(".deb")
                                                    for asset in release.get("assets", []))]
    best = max((version for version in versions if version), default=None)
    return ".".join(map(str, best)) if best and best > (parse_version(current) or (0, 0, 0)) else None
