"""The web pages from src/CalmSaver/Web, and the windows that show them."""

from __future__ import annotations

import json
import os
from pathlib import Path

import gi
gi.require_version("Gdk", "3.0")  # GTK 4 can be installed next to GTK 3.
gi.require_version("Gtk", "3.0")
gi.require_version("WebKit2", "4.1")
from gi.repository import Gdk, Gio, GLib, Gtk, WebKit2  # noqa: E402

try:
    gi.require_version("GtkLayerShell", "0.1")
    from gi.repository import GtkLayerShell
except (ValueError, ImportError):
    GtkLayerShell = None  # Optional: only KDE and other Wayland desktops with layer-shell use it.

INSTALLED = Path(__file__).is_relative_to("/usr")
WEB = Path("/usr/share/calmsaver/Web") if INSTALLED else Path(__file__).parents[2] / "src" / "CalmSaver" / "Web"
SCHEME = "calmsaver"
MIME = {".html": "text/html", ".js": "text/javascript", ".css": "text/css", ".json": "application/json", ".glsl": "text/plain"}

# Gives the pages the chrome.webview object they talk to on Windows.
BRIDGE = """
(() => {
  const listeners = [];
  window.calmPlatform = "linux";
  window.chrome = { webview: {
    postMessage: (message) => webkit.messageHandlers.host.postMessage(JSON.stringify(message)),
    addEventListener: (type, listener) => { if (type === "message") listeners.push(listener); }
  } };
  window.calmLog = [];
  window.calmReceive = (data) => calmLog.push(data.type + "@" + Math.round(performance.now()) + " listeners " + listeners.length) && listeners.forEach((listener) => listener({ data }));
})();
"""
_context = None


def _web_context() -> WebKit2.WebContext:
    global _context
    if _context is None:
        _context = WebKit2.WebContext.new_ephemeral()
        _context.register_uri_scheme(SCHEME, _serve)
        security = _context.get_security_manager()
        security.register_uri_scheme_as_secure(SCHEME)
        security.register_uri_scheme_as_cors_enabled(SCHEME)
    return _context


def _serve(request) -> None:
    file = (WEB / (request.get_path() or "").lstrip("/")).resolve()
    data = file.read_bytes() if file.is_relative_to(WEB.resolve()) and file.is_file() else None
    body = GLib.Bytes.new(data or b"")
    response = WebKit2.URISchemeResponse.new(Gio.MemoryInputStream.new_from_bytes(body), body.get_size())
    response.set_status(404 if data is None else 200, None)
    response.set_content_type(MIME.get(file.suffix, "application/octet-stream"))
    request.finish_with_response(response)


class Page:
    """Shows one page and passes messages, with the same protocol as the Windows version."""

    def __init__(self, path: str, on_ready, on_message):
        manager = WebKit2.UserContentManager()
        manager.add_script(WebKit2.UserScript.new(
            BRIDGE, WebKit2.UserContentInjectedFrames.TOP_FRAME, WebKit2.UserScriptInjectionTime.START, None, None))
        manager.connect("script-message-received::host",
                        lambda _, result: on_message(json.loads(result.get_js_value().to_string())))
        manager.register_script_message_handler("host")
        self.view = WebKit2.WebView(web_context=_web_context(), user_content_manager=manager)
        self.view.set_background_color(Gdk.RGBA(0, 0, 0, 1))
        settings = self.view.get_settings()
        settings.set_enable_webgl(True)
        settings.set_enable_write_console_messages_to_stdout(True)
        self.view.connect("context-menu", lambda *_: True)
        self.view.connect("load-changed", self._loaded)
        self.view.connect("web-process-terminated", self._crashed)
        self.view.connect("decide-policy", self._stay_inside)
        self.ready = False
        self._on_ready = on_ready
        self.view.load_uri(f"{SCHEME}://app/{path}")

    def post(self, message: dict) -> None:
        """Messages sent before the page is ready are dropped. `on_ready` sends the current state again."""
        if self.ready:
            self.run(f"calmReceive({json.dumps(message)})")

    def run(self, script: str, done=None) -> None:
        def finish(view, result):
            answer = None
            try:
                value = view.evaluate_javascript_finish(result)
                answer = None if value.is_undefined() else json.loads(value.to_json(0))
            except GLib.Error as error:
                print(f"CalmSaver page error: {error.message}", flush=True)
            if done:
                done(answer)
        self.view.evaluate_javascript(script, -1, None, None, None, finish)

    def _loaded(self, _view, event) -> None:
        if event == WebKit2.LoadEvent.FINISHED:
            self.ready = True
            self._on_ready()

    def _crashed(self, view, _reason) -> None:
        self.ready = False
        view.reload()

    @staticmethod
    def _stay_inside(_view, decision, kind) -> bool:
        if kind == WebKit2.PolicyDecisionType.NAVIGATION_ACTION and \
                not decision.get_navigation_action().get_request().get_uri().startswith(f"{SCHEME}://"):
            decision.ignore()
            return True
        return False


class Overlay:
    """Covers one display. On X11 it never takes the keyboard from the app in use."""

    def __init__(self, is_x11: bool, on_dismiss):
        self._is_x11 = is_x11
        self._look: dict = {}
        self._hide_timer = 0
        self._raise_timer = 0
        self.shown = False
        self.window = Gtk.Window(type=Gtk.WindowType.POPUP if is_x11 else Gtk.WindowType.TOPLEVEL)
        self.window.set_title("CalmSaver overlay")
        self.window.set_decorated(False)
        self.window.set_accept_focus(False)
        self._layered = not is_x11 and GtkLayerShell is not None and GtkLayerShell.is_supported()
        if self._layered:
            GtkLayerShell.init_for_window(self.window)
            GtkLayerShell.set_layer(self.window, GtkLayerShell.Layer.OVERLAY)
            GtkLayerShell.set_exclusive_zone(self.window, -1)
            for edge in (GtkLayerShell.Edge.TOP, GtkLayerShell.Edge.BOTTOM, GtkLayerShell.Edge.LEFT, GtkLayerShell.Edge.RIGHT):
                GtkLayerShell.set_anchor(self.window, edge, True)
        self.page = Page("saver/index.html", self._ready, lambda message: message.get("type") == "dismiss" and on_dismiss())
        self.window.add(self.page.view)

    def show(self, look: dict, display) -> None:
        self._look = look
        self.shown = True
        self._cancel_hide()
        rect = display.rect
        if self._is_x11:
            self.window.set_default_size(rect.width, rect.height)
            self.window.resize(rect.width, rect.height)
            self.window.move(rect.x, rect.y)
            # Windows that open later would cover a popup, so it is raised again while it is shown.
            self._raise_timer = self._raise_timer or GLib.timeout_add(1000, self._raise)
        elif self._layered:
            GtkLayerShell.set_monitor(self.window, Gdk.Display.get_default().get_monitor(display.index - 1))
        else:
            self.window.fullscreen_on_monitor(Gdk.Screen.get_default(), display.index - 1)
        if os.environ.get("CALM_TRY") == "page-first" and not self.page.ready:
            return
        self.window.show_all()
        self.window.get_window().set_cursor(Gdk.Cursor.new_from_name(self.window.get_display(), "none"))
        self.page.post({"type": "show", **look})

    def update(self, look: dict) -> None:
        self._look = look
        if self.shown:
            self.page.post({"type": "updateConfig", **look})

    def fade_out(self, ms: int) -> None:
        self.shown = False
        self.page.post({"type": "fadeOut", "durationMs": max(50, ms)})
        self._cancel_hide()
        self._hide_timer = GLib.timeout_add(max(60, ms + 40), self._hide)

    def hide_now(self) -> None:
        self.shown = False
        self._cancel_hide()
        self._hide()

    def _raise(self) -> bool:
        if self.shown and self.window.get_window():
            self.window.get_window().raise_()
            return True
        self._raise_timer = 0
        return False

    def _hide(self) -> bool:
        self._hide_timer = 0
        self.page.post({"type": "pause"})
        self.window.hide()
        return False

    def _cancel_hide(self) -> None:
        if self._hide_timer:
            GLib.source_remove(self._hide_timer)
            self._hide_timer = 0

    def _ready(self) -> None:
        if os.environ.get("CALM_TRY") == "page-first" and self.shown:
            self.window.show_all()
        self.page.post({"type": "show", **self._look, "fadeInMs": 0} if self.shown else {"type": "pause"})
        if os.environ.get("CALM_TRY") == "remap" and self.shown:
            GLib.timeout_add(300, lambda: self.window.hide() or self.window.show_all())


def show_number(display, is_x11: bool) -> None:
    """Shows a display's number for a moment."""
    window = Gtk.Window(type=Gtk.WindowType.POPUP if is_x11 else Gtk.WindowType.TOPLEVEL)
    window.set_decorated(False)
    window.set_accept_focus(False)
    label = Gtk.Label()
    label.set_markup(f'<span font="64" weight="light">{display.index}</span>\n{GLib.markup_escape_text(display.name)}')
    label.set_justify(Gtk.Justification.CENTER)
    window.add(label)
    window.set_default_size(260, 170)
    window.move(display.rect.x + (display.rect.width - 260) // 2, display.rect.y + (display.rect.height - 170) // 2)
    window.show_all()
    GLib.timeout_add(2000, window.destroy)
