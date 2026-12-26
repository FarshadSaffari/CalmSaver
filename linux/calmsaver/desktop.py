"""What CalmSaver reads from the desktop. Everything stays in memory and nothing is stored."""

from __future__ import annotations

import ctypes
import os
import subprocess
import time

import gi
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, Gio, GLib  # noqa: E402

from .core import Display, Player, Rect, Window, fullscreen_displays, media_displays  # noqa: E402

CAPTURE_APPS = {"obs", "obs-studio", "streamlabs", "simplescreenrecorder"}
GUARD_CACHE_MS = 2500
DBUS_TIMEOUT_MS = 500


def now_ms() -> int:
    return time.monotonic_ns() // 1_000_000


def current_displays() -> list[Display]:
    screen = Gdk.Display.get_default()
    displays, seen = [], {}
    for index in range(screen.get_n_monitors()):
        monitor = screen.get_monitor(index)
        area = monitor.get_geometry()
        name = " ".join(filter(None, (monitor.get_manufacturer(), monitor.get_model()))) or f"Display {index + 1}"
        seen[name] = seen.get(name, 0) + 1
        key = name if seen[name] == 1 else f"{name} #{seen[name]}"
        displays.append(Display(key, index + 1, name, monitor.is_primary(),
                                Rect(area.x, area.y, area.width, area.height), round(monitor.get_refresh_rate() / 1000)))
    if displays and not any(display.is_primary for display in displays):
        first = displays[0]
        displays[0] = Display(first.key, first.index, first.name, True, first.rect, first.refresh_hz)
    return displays


def dbus_call(name: str, path: str, interface: str, method: str, arguments=None):
    """Returns the unpacked reply, or None when the service is missing."""
    try:
        connection = Gio.bus_get_sync(Gio.BusType.SESSION, None)
        return connection.call_sync(name, path, interface, method, arguments, None,
                                    Gio.DBusCallFlags.NO_AUTO_START, DBUS_TIMEOUT_MS, None).unpack()
    except GLib.Error:
        return None


def playing_media() -> list[Player]:
    bus = ("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus")
    names = dbus_call(*bus, "ListNames")
    players = []
    for name in names[0] if names else []:
        if not name.startswith("org.mpris.MediaPlayer2."):
            continue
        reply = dbus_call(name, "/org/mpris/MediaPlayer2", "org.freedesktop.DBus.Properties", "GetAll",
                          GLib.Variant("(s)", ("org.mpris.MediaPlayer2.Player",)))
        if not reply or reply[0].get("PlaybackStatus") != "Playing":
            continue
        pid = dbus_call(*bus, "GetConnectionUnixProcessID", GLib.Variant("(s)", (name,)))
        title = (reply[0].get("Metadata") or {}).get("xesam:title") or ""
        players.append(Player(pid[0] if pid else 0, name.split(".")[3], str(title)))
    return players


def microphone_in_use() -> bool:
    """True while an app records from a real input. Recording what is playing does not count."""
    def rows(kind):
        try:
            output = subprocess.run(["pactl", "list", "short", kind], capture_output=True, text=True, timeout=1).stdout
        except (OSError, subprocess.TimeoutExpired):
            return []
        return [row for row in (line.split("\t") for line in output.splitlines()) if len(row) > 1]

    recording = {row[1] for row in rows("source-outputs")}
    return bool(recording) and any(row[0] in recording and not row[1].endswith(".monitor") for row in rows("sources"))


def capture_app_running() -> bool:
    for entry in os.scandir("/proc"):
        if entry.name.isdigit():
            try:
                with open(f"/proc/{entry.name}/comm", encoding="utf-8") as file:
                    if file.read().strip().lower() in CAPTURE_APPS:
                        return True
            except OSError:
                continue
    return False


class Desktop:
    """Shared checks. The two subclasses differ in how much the desktop lets an app see."""

    whole_desk = False
    supported = True
    notice: str | None = None
    hotkey_label = "Ctrl+Shift+Alt+S"
    hotkey_registered = False

    def __init__(self):
        self.input_count = 0
        self._idle_ms = 0
        self._guards: dict[str, str] = {}
        self._guards_ms = -GUARD_CACHE_MS

    def idle_ms(self) -> int:
        raise NotImplementedError

    def poll_input(self) -> bool:
        """Counts input. The idle time drops whenever a key, a button or the pointer was used."""
        idle = self.idle_ms()
        new = idle < self._idle_ms
        self._idle_ms = idle
        self.input_count += new
        return new

    def pointer(self) -> tuple[int, int] | None:
        return None

    def focused_display(self, displays) -> str | None:
        return None

    def set_hotkey(self, enabled: bool, action) -> None:
        pass

    def guards(self, displays, config: dict) -> dict[str, str]:
        if now_ms() - self._guards_ms >= GUARD_CACHE_MS:
            self._guards = self._evaluate(displays, config)
            self._guards_ms = now_ms()
        return self._guards

    def refresh_guards(self) -> None:
        self._guards_ms = -GUARD_CACHE_MS

    def _evaluate(self, displays, config: dict) -> dict[str, str]:
        def everywhere(reason):
            return {display.key: reason for display in displays}
        if config["pauseOnActiveCall"] and microphone_in_use():
            return everywhere("Microphone in use")
        if config["pauseOnScreenShare"] and capture_app_running():
            return everywhere("Screen capture active")
        return self._window_reasons(displays, config)

    def _window_reasons(self, displays, config: dict) -> dict[str, str]:
        raise NotImplementedError


class _ScreenSaverInfo(ctypes.Structure):
    _fields_ = [("window", ctypes.c_ulong), ("state", ctypes.c_int), ("kind", ctypes.c_int),
                ("til_or_since", ctypes.c_ulong), ("idle", ctypes.c_ulong), ("event_mask", ctypes.c_ulong)]


class _X11Idle:
    """Reads the idle time through libXss, because older python3-xlib versions cannot."""

    def __init__(self):
        self._x11 = ctypes.CDLL("libX11.so.6")
        self._xss = ctypes.CDLL("libXss.so.1")
        self._x11.XOpenDisplay.restype = ctypes.c_void_p
        self._x11.XDefaultRootWindow.restype = ctypes.c_ulong
        self._x11.XDefaultRootWindow.argtypes = [ctypes.c_void_p]
        self._xss.XScreenSaverQueryInfo.argtypes = [ctypes.c_void_p, ctypes.c_ulong, ctypes.POINTER(_ScreenSaverInfo)]
        self._display = self._x11.XOpenDisplay(None)
        self._root = self._x11.XDefaultRootWindow(self._display)
        self._info = _ScreenSaverInfo()

    def read(self) -> int:
        self._xss.XScreenSaverQueryInfo(self._display, self._root, ctypes.byref(self._info))
        return self._info.idle


class X11Desktop(Desktop):
    """Everything the Windows version knows: the pointer, the focused window and the window list."""

    def __init__(self):
        super().__init__()
        from Xlib import X, XK, display as xdisplay
        self._X = X
        self._x = xdisplay.Display()
        self._root = self._x.screen().root
        self._s_key = self._x.keysym_to_keycode(XK.XK_s)
        self._action = None
        self._idle = _X11Idle()
        self._x.set_error_handler(lambda *_: None)  # Windows can close while they are being read.
        GLib.io_add_watch(self._x.fileno(), GLib.PRIORITY_DEFAULT, GLib.IO_IN, self._read_events)

    def idle_ms(self) -> int:
        return self._idle.read()

    def pointer(self) -> tuple[int, int]:
        scale = self._scale()
        position = self._root.query_pointer()
        return position.root_x // scale, position.root_y // scale

    def focused_display(self, displays) -> str | None:
        active = self._property(self._root, "_NET_ACTIVE_WINDOW")
        window = self._describe(active[0]) if active and active[0] else None
        if not window or not displays:
            return None
        return max(displays, key=lambda display: display.rect.overlap(window.rect)).key

    def _window_reasons(self, displays, config: dict) -> dict[str, str]:
        windows = self._windows()
        reasons = {}
        if config["pauseOnMediaPlaying"]:
            reasons.update(dict.fromkeys(media_displays(playing_media(), windows, displays), "Media playing"))
        if config["pauseOnFullscreenApp"]:
            reasons.update(dict.fromkeys(fullscreen_displays(windows, displays), "Fullscreen app"))
        return reasons

    def set_hotkey(self, enabled: bool, action) -> None:
        """Grabs the shortcut with every state of Caps Lock and Num Lock."""
        from Xlib import error
        X = self._X
        self._action = action
        self._root.ungrab_key(self._s_key, X.AnyModifier)
        self.hotkey_registered = False
        if enabled:
            refused = error.CatchError(error.BadAccess)
            for lock in (0, X.LockMask, X.Mod2Mask, X.LockMask | X.Mod2Mask):
                self._root.grab_key(self._s_key, X.ControlMask | X.ShiftMask | X.Mod1Mask | lock, False,
                                    X.GrabModeAsync, X.GrabModeAsync, onerror=refused)
            self._x.sync()
            self.hotkey_registered = refused.get_error() is None
        self._x.flush()

    def _read_events(self, *_) -> bool:
        while self._x.pending_events():
            if self._x.next_event().type == self._X.KeyPress and self._action:
                self._action()
        return True

    @staticmethod
    def _scale() -> int:
        return max(1, Gdk.Display.get_default().get_monitor(0).get_scale_factor())  # X11 uses one scale for all.

    def _property(self, window, name: str):
        value = window.get_full_property(self._x.intern_atom(name), self._X.AnyPropertyType)
        return value.value if value else None

    def _describe(self, window_id: int) -> Window | None:
        from Xlib import error
        try:
            window = self._x.create_resource_object("window", window_id)
            states = {self._x.get_atom_name(atom) for atom in self._property(window, "_NET_WM_STATE") or []}
            if "_NET_WM_STATE_HIDDEN" in states or window.get_attributes().map_state != self._X.IsViewable:
                return None
            size = window.get_geometry()
            origin = self._root.translate_coords(window, 0, 0)
            left, right, top, bottom = (list(self._property(window, "_NET_FRAME_EXTENTS") or []) + [0] * 4)[:4]
            pid = self._property(window, "_NET_WM_PID")
            title = self._property(window, "_NET_WM_NAME") or window.get_wm_name() or ""
            scale = self._scale()
            return Window(
                pid[0] if pid else 0, " ".join(window.get_wm_class() or ()),
                title.decode("utf-8", "replace") if isinstance(title, bytes) else str(title),
                Rect((origin.x - left) // scale, (origin.y - top) // scale,
                     (size.width + left + right) // scale, (size.height + top + bottom) // scale),
                "_NET_WM_STATE_FULLSCREEN" in states)
        except (error.XError, AttributeError, TypeError):
            return None  # The window closed meanwhile.

    def _windows(self) -> list[Window]:
        """Visible windows of other apps, front to back."""
        stacked = self._property(self._root, "_NET_CLIENT_LIST_STACKING") or self._property(self._root, "_NET_CLIENT_LIST") or []
        windows = (self._describe(window_id) for window_id in reversed(list(stacked)))
        return [window for window in windows if window and window.pid != os.getpid()]


class WaylandDesktop(Desktop):
    """Wayland hides the pointer and other windows from apps. Only the idle time of the whole desk is known."""

    whole_desk = True
    notice = "On Wayland, any input wakes every display, because apps cannot see where the pointer is"
    hotkey_label = "not available on Wayland"

    def __init__(self):
        super().__init__()
        self.supported = self._read_idle() is not None

    @staticmethod
    def _read_idle() -> int | None:
        gnome = dbus_call("org.gnome.Mutter.IdleMonitor", "/org/gnome/Mutter/IdleMonitor/Core",
                          "org.gnome.Mutter.IdleMonitor", "GetIdletime")
        if gnome:
            return gnome[0]
        kde = dbus_call("org.freedesktop.ScreenSaver", "/ScreenSaver", "org.freedesktop.ScreenSaver", "GetSessionIdleTime")
        return kde[0] if kde else None

    def idle_ms(self) -> int:
        return self._read_idle() or 0

    def _window_reasons(self, displays, config: dict) -> dict[str, str]:
        """Video players ask the desktop to stay on. Music alone does not."""
        if not config["pauseOnMediaPlaying"]:
            return {}
        idle_flag = 8
        gnome = dbus_call("org.gnome.SessionManager", "/org/gnome/SessionManager", "org.gnome.SessionManager",
                          "IsInhibited", GLib.Variant("(u)", (idle_flag,)))
        kde = dbus_call("org.freedesktop.PowerManagement", "/org/freedesktop/PowerManagement/Inhibit",
                        "org.freedesktop.PowerManagement.Inhibit", "HasInhibit")
        blocked = (gnome and gnome[0]) or (kde and kde[0])
        return {display.key: "Media playing" for display in displays} if blocked else {}


def open_desktop() -> Desktop:
    return X11Desktop() if "X11" in Gdk.Display.get_default().__gtype__.name else WaylandDesktop()
