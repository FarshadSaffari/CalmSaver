"""The app: a tray icon, a settings window and one overlay per display."""

from __future__ import annotations

import json
import os
import sys
import threading
import urllib.request
from pathlib import Path

import gi
gi.require_version("Gdk", "3.0")  # GTK 4 can be installed next to GTK 3.
gi.require_version("Gtk", "3.0")
from gi.repository import Gdk, Gio, GLib, Gtk  # noqa: E402

from .core import ConfigStore, IdleTracker, load_scenes, newer_version, normalize_config, normalize_monitor  # noqa: E402
from .desktop import current_displays, now_ms, open_desktop  # noqa: E402
from .pages import INSTALLED, WEB, Overlay, Page, release_browser, show_number  # noqa: E402

try:
    gi.require_version("AyatanaAppIndicator3", "0.1")
    from gi.repository import AyatanaAppIndicator3 as Indicator
except (ValueError, ImportError):
    Indicator = None  # Without a tray, starting CalmSaver again opens the settings.

APP_ID = "com.farshad_saffari.CalmSaver"
TICK_MS = 150
STATUS_PUSH_MS = 900
FOCUS_SETTLE_MS = 1000
RELEASE_MS = 1000  # A closed page still finishes its last messages.
RELEASES_API = "https://api.github.com/repos/FarshadSaffari/CalmSaver/releases?per_page=20"
# The page sends only a key, so it can never make the app open any other address.
LINKS = {
    "website": "https://www.farshad-saffari.com/",
    "about": "https://www.farshad-saffari.com/index.php/aboutme/",
    "project": "https://www.farshad-saffari.com/index.php/portfolio/calmsaver/",
    "source": "https://github.com/FarshadSaffari/CalmSaver",
    "releases": "https://github.com/FarshadSaffari/CalmSaver/releases",
}


def app_version() -> str:
    if INSTALLED:
        return Path("/usr/share/calmsaver/version").read_text().strip()
    project = Path(__file__).parents[2] / "src" / "CalmSaver" / "CalmSaver.csproj"
    return project.read_text(encoding="utf-8").split("<Version>")[1].split("</Version>")[0]


class LoginItem:
    path = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config") / "autostart" / "calmsaver.desktop"

    @classmethod
    def enabled(cls) -> bool:
        return cls.path.exists()

    @classmethod
    def set(cls, enabled: bool) -> None:
        try:
            if enabled:
                cls.path.parent.mkdir(parents=True, exist_ok=True)
                cls.path.write_text("[Desktop Entry]\nType=Application\nName=CalmSaver\nExec=calmsaver --minimized\nIcon=calmsaver\n")
            else:
                cls.path.unlink(missing_ok=True)
        except OSError as error:
            print(f"CalmSaver could not change the login item: {error}", file=sys.stderr)


class App(Gtk.Application):
    def __init__(self, store: ConfigStore | None = None, app_id: str = APP_ID):
        super().__init__(application_id=app_id, flags=Gio.ApplicationFlags.HANDLES_COMMAND_LINE)
        self.store = store or ConfigStore()
        self.config = self.store.load()
        self.scenes = load_scenes(WEB / "scenes")
        self.version = app_version()
        self.displays = []
        self.overlays: dict[str, Overlay] = {}
        # The settings window and the overlays exist only while they are on screen. Each one needs a browser,
        # and the browser is most of the memory CalmSaver uses.
        self.window = self.page = self.desktop = None
        self._window_size = (1080, 720)
        self._tracker = IdleTracker()
        self._snapshots = []
        self._focused = None
        self._ignore_focus_until = 0
        self._last_push = 0
        self._locked = False

    # --- Start ------------------------------------------------------------------------------

    def do_startup(self):
        Gtk.Application.do_startup(self)
        Gtk.Settings.get_default().set_property("gtk-application-prefer-dark-theme", True)
        self.desktop = open_desktop()
        if not self.desktop.supported:
            print("CalmSaver cannot read the idle time on this desktop. It needs X11, GNOME or KDE Plasma.", file=sys.stderr)
        self.config["startWithWindows"] = LoginItem.enabled()
        self._refresh_displays()
        screen = Gdk.Screen.get_default()
        screen.connect("monitors-changed", lambda *_: self._displays_changed())
        screen.connect("size-changed", lambda *_: self._displays_changed())
        self._watch_lock()
        self._build_tray()
        self.desktop.set_hotkey(self.config["hotkeyEnabled"], self.sleep_idle_or_wake)
        self._update_menu()
        GLib.timeout_add(TICK_MS, self._on_timer)
        self.hold()  # Keeps running without a window.

    def do_command_line(self, command) -> int:
        minimized = "--minimized" in command.get_arguments()
        wants_window = not self.store.exists or not (minimized or self.config["startMinimizedToTray"]) or Indicator is None
        if command.get_is_remote() or wants_window:
            self.open_settings()
        return 0

    def _watch_lock(self) -> None:
        bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
        for desktop in ("gnome", "freedesktop", "cinnamon", "mate"):
            bus.signal_subscribe(None, f"org.{desktop}.ScreenSaver", "ActiveChanged", None, None, Gio.DBusSignalFlags.NONE,
                                 lambda *details: self._set_locked(details[5].unpack()[0]))

    def _set_locked(self, locked: bool) -> None:
        self._locked = locked
        self._tracker.wake_all(now_ms())
        if locked:
            for overlay in list(self.overlays.values()):
                overlay.close_now()

    # --- Loop -------------------------------------------------------------------------------

    def _on_timer(self) -> bool:
        self._tick()
        return True

    def _tick(self, push: bool = False) -> None:
        if self._locked:
            return
        now = now_ms()
        if self.desktop.poll_input() or self._focused is None:
            self._focused = self.desktop.focused_display(self.displays)
        # Closing settings can move the focus to a window behind a screensaver. Nobody chose that display,
        # so the click or key that did it counts for the display with the cursor.
        focused = self._focused if now >= self._ignore_focus_until else None
        cursor = self.desktop.pointer()
        result = self._tracker.update(now, self.displays, self.config, cursor, self._display_at(cursor), focused,
                                      self.desktop.input_count, self.desktop.guards(self.displays, self.config["guards"]),
                                      self.desktop.whole_desk)
        for display in result.to_sleep:
            self._show_overlay(display, self.config["fadeInMs"])
        for display in result.to_wake:
            if display.key in self.overlays:
                self.overlays[display.key].fade_out(self.config["fadeOutMs"])
        self._snapshots = result.snapshots
        if self.page and (push or now - self._last_push >= STATUS_PUSH_MS):
            self._last_push = now
            self._push_status()

    def _display_at(self, point) -> str | None:
        return next((display.key for display in self.displays if point and display.rect.contains(*point)), None)

    def _look(self, key: str, fade_ms: int = 0) -> dict:
        monitor = self.config["monitors"].get(key) or normalize_monitor()
        scene = next((scene for scene in self.scenes if scene["id"] == monitor["sceneId"]), {})
        return {
            "fadeInMs": fade_ms, "sceneId": monitor["sceneId"],
            "sceneParams": monitor["sceneParams"].get(monitor["sceneId"], {}), "overlay": monitor["overlay"],
            "targetFps": self.config["targetFps"], "renderScale": self.config["renderScale"],
            "sceneDefaultScale": scene.get("defaultRenderScale", 1.0),
        }

    def _show_overlay(self, display, fade_ms: int) -> None:
        if display.key not in self.overlays:
            self.overlays[display.key] = Overlay(not self.desktop.whole_desk, lambda: self._dismiss(display.key),
                                                 lambda: self._overlay_closed(display.key))
        self.overlays[display.key].show(self._look(display.key, fade_ms), display)

    def _overlay_closed(self, key: str) -> None:
        self.overlays.pop(key, None)
        GLib.timeout_add(RELEASE_MS, self._release_browser_if_unused)

    def _release_browser_if_unused(self) -> bool:
        if not self.overlays and self.window is None:
            release_browser()
        return False

    def _dismiss(self, key: str) -> None:
        self._tracker.wake(key, now_ms())
        self._tick(push=True)

    def _refresh_displays(self) -> None:
        self.displays = current_displays()
        for display in self.displays:
            self.config["monitors"].setdefault(display.key, normalize_monitor())
        self.desktop.refresh_guards()
        self._focused = None

    def _displays_changed(self) -> None:
        self._refresh_displays()
        present = {display.key: display for display in self.displays}
        for key in [key for key in self.overlays if key not in present]:
            self.overlays[key].close_now()
        for key in self._tracker.sleeping & present.keys():
            self._show_overlay(present[key], 0)
        self._tick(push=True)
        self._push_state()

    # --- Actions ----------------------------------------------------------------------------

    def sleep_idle_or_wake(self, *_) -> None:
        if self._locked:
            return
        if self._tracker.sleeping:
            self._tracker.wake_all(now_ms())
        else:
            active = self._display_at(self.desktop.pointer()) or self._focused
            self._tracker.force_sleep_idle(self.displays, self.config, active, now_ms())
        self._tick(push=True)

    def preview(self, key: str) -> None:
        self._tracker.force_preview(key, now_ms())
        self._tick(push=True)

    def toggle_pause(self) -> None:
        self.config["globalPaused"] = not self.config["globalPaused"]
        self._apply()

    def set_login(self, enabled: bool) -> None:
        LoginItem.set(enabled)
        self.config["startWithWindows"] = LoginItem.enabled()

    def _apply(self, push_state: bool = False) -> None:
        self.store.save(self.config)
        self._update_menu()
        for key in self._tracker.sleeping & self.overlays.keys():
            self.overlays[key].update(self._look(key))
        self._tick(push=True)
        if push_state:
            self._push_state()

    # --- Settings window --------------------------------------------------------------------

    def open_settings(self, *_) -> None:
        self._refresh_displays()
        if self.window is None:
            self.page = Page("settings/index.html", self._push_state, self._handle)
            self.window = Gtk.Window(title="CalmSaver")
            self.window.set_icon_name("calmsaver")
            self.window.set_default_size(*self._window_size)
            self.window.add(self.page.view)
            self.window.connect("delete-event", self.close_settings)
        self.window.show_all()
        self.window.present()
        self._push_state()
        self.page.post({"type": "resumePreview"})

    def close_settings(self, *_) -> bool:
        if self.window is not None:
            self._window_size = self.window.get_size()
            self.page.close()
            self.window.destroy()
            self.window = self.page = None
            self._ignore_focus_until = now_ms() + FOCUS_SETTLE_MS
            GLib.timeout_add(RELEASE_MS, self._release_browser_if_unused)
        return True  # It is closed already, and CalmSaver keeps running.

    def _status(self) -> dict:
        return {
            "displays": self._snapshots, "globalPaused": self.config["globalPaused"],
            "startWithWindows": self.config["startWithWindows"],
            "hotkeyRegistered": self.desktop.hotkey_registered or self.desktop.whole_desk,
            "hotkeyLabel": self.desktop.hotkey_label,
        }

    def _push_status(self) -> None:
        self.page.post({"type": "statusUpdate", "payload": self._status()})

    def _push_state(self) -> None:
        if self.page is None:
            return
        if [row["monitorKey"] for row in self._snapshots] != [display.key for display in self.displays]:
            self._tick()
        self.page.post({"type": "state", "payload": {
            **self._status(), "config": self.config, "scenes": self.scenes,
            "version": self.version, "notice": self.desktop.notice,
        }})

    def _handle(self, message: dict) -> None:
        kind, key = message.get("type"), message.get("monitorKey")
        monitors = self.config["monitors"]
        known = any(display.key == key for display in self.displays)
        if kind == "ready":
            self._push_state()
        elif kind == "updateMonitorConfig" and known:
            monitors[key] = normalize_monitor(message.get("monitorConfig"))
            self._apply()
        elif kind == "applyTimeoutToAll":
            for display in self.displays:
                monitors[display.key] = normalize_monitor({
                    **monitors[display.key], "timeoutSeconds": message.get("timeoutSeconds"),
                    "useSecondsUnit": message.get("useSecondsUnit")})
            self._apply(push_state=True)
        elif kind == "applyStyleToAll":
            source = normalize_monitor(message.get("monitorConfig"))
            for display in self.displays:
                own = monitors[display.key]
                monitors[display.key] = normalize_monitor({
                    **own, "sceneId": source["sceneId"], "overlay": source["overlay"],
                    "sceneParams": {**own["sceneParams"], **source["sceneParams"]}})
            self._apply(push_state=True)
        elif kind == "updateGuards":
            self.config = normalize_config({**self.config, "guards": message.get("guards")})
            self.desktop.refresh_guards()
            self._apply()
        elif kind == "updateGeneral":
            self._update_general(message)
        elif kind == "previewDisplay" and known:
            self.preview(key)
        elif kind == "sleepIdleNow":
            self.sleep_idle_or_wake()
        elif kind == "identifyDisplays":
            self.identify()
        elif kind == "refreshDisplays":
            self._displays_changed()
        elif kind == "togglePause":
            self.toggle_pause()
        elif kind == "openLink" and message.get("link") in LINKS:
            Gtk.show_uri_on_window(self.window, LINKS[message["link"]], Gdk.CURRENT_TIME)
        elif kind == "checkForUpdates":
            threading.Thread(target=self._check_for_updates, daemon=True).start()

    def _update_general(self, message: dict) -> None:
        fields = ("startMinimizedToTray", "hotkeyEnabled", "fadeInMs", "fadeOutMs", "targetFps", "renderScale")
        self.config = normalize_config({**self.config, **{name: message[name] for name in fields if name in message}})
        if self.config["startWithWindows"] != (message.get("startWithWindows") is True):
            self.set_login(message.get("startWithWindows") is True)
        self.desktop.set_hotkey(self.config["hotkeyEnabled"], self.sleep_idle_or_wake)
        self._apply()

    def _check_for_updates(self) -> None:
        try:
            request = urllib.request.Request(RELEASES_API, headers={"User-Agent": "CalmSaver"})
            with urllib.request.urlopen(request, timeout=10) as reply:
                newer = newer_version(json.load(reply), self.version)
            result = {"status": "available", "version": newer} if newer else {"status": "current"}
        except (OSError, ValueError, AttributeError, KeyError, TypeError):
            result = {"status": "failed"}
        GLib.idle_add(lambda: self.page and self.page.post({"type": "updateResult", **result}))

    def identify(self, *_) -> None:
        for display in self.displays:
            show_number(display, not self.desktop.whole_desk)

    # --- Tray -------------------------------------------------------------------------------

    def _build_tray(self) -> None:
        menu = Gtk.Menu()

        def add(item, action=None):
            if action:
                item.connect("activate", action)
            menu.append(item)
            return item

        add(Gtk.MenuItem(label="Open CalmSaver settings"), self.open_settings)
        self._sleep_item = add(Gtk.MenuItem(label="Sleep inactive displays now"), self.sleep_idle_or_wake)
        self._pause_item = add(Gtk.CheckMenuItem(label="Pause all screensavers"), self._pause_clicked)
        add(Gtk.SeparatorMenuItem())
        add(Gtk.MenuItem(label="Identify displays"), self.identify)
        self._login_item = add(Gtk.CheckMenuItem(label="Open at login"), self._login_clicked)
        add(Gtk.SeparatorMenuItem())
        add(Gtk.MenuItem(label="Quit CalmSaver"), lambda *_: self.quit())
        menu.show_all()
        self._menu = menu
        if Indicator:
            icon = "calmsaver-symbolic" if INSTALLED else str(Path(__file__).parents[1] / "packaging" / "calmsaver-symbolic.svg")
            self._tray = Indicator.Indicator.new("calmsaver", icon, Indicator.IndicatorCategory.APPLICATION_STATUS)
            self._tray.set_title("CalmSaver")
            self._tray.set_menu(menu)
            self._tray.set_status(Indicator.IndicatorStatus.ACTIVE)

    def _pause_clicked(self, item) -> None:
        if item.get_active() != self.config["globalPaused"]:
            self.toggle_pause()

    def _login_clicked(self, item) -> None:
        if item.get_active() != self.config["startWithWindows"]:
            self.set_login(item.get_active())
            self._apply(push_state=True)

    def _update_menu(self) -> None:
        self._pause_item.set_active(self.config["globalPaused"])
        self._login_item.set_active(self.config["startWithWindows"])
        shortcut = f" ({self.desktop.hotkey_label})" if self.desktop.hotkey_registered else ""
        self._sleep_item.set_label(f"Sleep inactive displays now{shortcut}")
