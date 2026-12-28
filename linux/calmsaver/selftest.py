"""Runs the real app with a temporary settings file on a test desktop: scenes, settings, sleeping and waking."""

from __future__ import annotations

import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

from gi.repository import GLib, WebKit2

from .app import App
from .core import ConfigStore, normalize_config
from .desktop import dbus_call


def run(folder: str) -> int:
    test = SelfTest(Path(folder))
    test.app.run([])
    print("SELF-TEST PASS" if not test.failures else f"SELF-TEST FAIL: {test.failures} problem(s)", flush=True)
    return 1 if test.failures else 0


class SelfTest:
    def __init__(self, folder: Path):
        folder.mkdir(parents=True, exist_ok=True)
        self.folder = folder
        self.failures = 0
        self._loop = GLib.MainContext.default()
        store = ConfigStore(Path(tempfile.mkdtemp()) / "config.json")
        store.save(normalize_config({"globalPaused": True, "guards": {"pauseOnActiveCall": False}}))
        self.app = App(store, "com.farshad_saffari.CalmSaverTest")
        GLib.timeout_add(1500, self._start)

    def _start(self) -> bool:
        try:
            self._run()
        except Exception as error:  # A crash is a failed test, not a hanging one.
            self.check(False, f"crashed: {type(error).__name__}: {error}")
        self.app.quit()
        return False

    def check(self, ok: bool, what: str) -> None:
        print(f"{'ok  ' if ok else 'FAIL'} {what}", flush=True)
        self.failures += not ok

    def _until(self, done: list):
        while not done:
            self._loop.iteration(True)
        return done[0]

    def wait(self, seconds: float) -> None:
        done = []
        GLib.timeout_add(int(seconds * 1000), lambda: bool(done.append(True)))
        self._until(done)

    def js(self, page, script: str):
        done = []
        page.run(f"(() => {{ const r = ({script}); return r === undefined ? null : r; }})()", done.append)
        return self._until(done)

    def picture(self, page, name: str) -> None:
        done = []
        page.view.get_snapshot(WebKit2.SnapshotRegion.VISIBLE, WebKit2.SnapshotOptions.NONE, None,
                               lambda view, result: done.append(view.get_snapshot_finish(result)))
        self._until(done).write_to_png(str(self.folder / f"{name}.png"))

    def screen(self, name: str) -> float:
        """Saves a picture of the real screen and returns how much of the first display is lit, in percent."""
        file, rect = str(self.folder / f"{name}.png"), self.app.displays[0].rect
        if self.app.desktop.whole_desk:  # GNOME only allows this in the test's --unsafe-mode.
            dbus_call("org.gnome.Shell.Screenshot", "/org/gnome/Shell/Screenshot", "org.gnome.Shell.Screenshot",
                      "Screenshot", GLib.Variant("(bbs)", (False, False, file)))
        else:
            subprocess.run(["import", "-window", "root", file], check=True)
        area = f"{rect.width}x{rect.height}+{rect.x}+{rect.y}"
        mean = subprocess.run(["convert", file, "-crop", area, "-colorspace", "Gray", "-threshold", "20%", "-format", "%[fx:100*mean]", "info:"],
                              capture_output=True, text=True, check=True).stdout
        return float(mean)

    def memory(self, when: str) -> list[str]:
        """Prints the private memory of the app and its browser, and returns the names of the browser's processes."""
        parents, names = {}, {}
        for entry in Path("/proc").glob("[0-9]*/stat"):
            try:
                pid, rest = entry.read_text().split(" (", 1)
            except OSError:
                continue  # It ended meanwhile.
            name, rest = rest.rsplit(") ", 1)
            parents[int(pid)], names[int(pid)] = int(rest.split()[1]), name
        family = [os.getpid()]
        for pid in family:
            family += [child for child, parent in parents.items() if parent == pid]
        sizes = {}
        for pid in family:
            try:
                lines = Path(f"/proc/{pid}/smaps_rollup").read_text().splitlines()
            except OSError:
                continue
            sizes[pid] = sum(int(line.split()[1]) for line in lines if line.startswith("Private_")) / 1024
        print(f"memory: {when}: {sum(sizes.values()):.0f} MB private, "
              + ", ".join(f"{names[pid]} {size:.0f}" for pid, size in sizes.items()), flush=True)
        parts, area = {}, ""
        for line in Path("/proc/self/smaps").read_text().splitlines():
            words = line.split()
            if "-" in words[0] and not words[0].endswith(":"):
                area = Path(words[5]).name if len(words) > 5 else "unnamed"
            elif line.startswith("Private_"):
                parts[area] = parts.get(area, 0) + int(words[1]) / 1024
        largest = sorted(parts.items(), key=lambda part: -part[1])[:7]
        print("memory:   the app itself: " + ", ".join(f"{name} {size:.0f}" for name, size in largest), flush=True)
        return [names[pid] for pid in sizes if names[pid].startswith("WebKit")]

    def move(self, display, offset: int) -> None:
        subprocess.run(["xdotool", "mousemove", str(display.rect.x + 200 + offset), str(display.rect.y + 220)], check=True)
        self.wait(0.7)

    def _run(self) -> None:
        app = self.app
        self.check(len(app.displays) >= 1, "displays: " + "; ".join(f"{d.index} {d.key} {d.rect}" for d in app.displays))
        self.check(len(app.scenes) == 8, f"scenes: {len(app.scenes)}")
        if "--first-scene" in sys.argv:  # Only checks the very first sleep after a start.
            app.preview(app.displays[0].key)
            self.wait(5)
            lit = self.screen("first-scene")
            self.check(lit > 1, f"the first scene is drawn ({lit:.1f}% lit)")
            return
        self.memory("after the start")
        self._check_settings()
        self._check_scenes()
        self.memory("settings and one scene open")
        if app.desktop.whole_desk:
            self._check_whole_desk()
        elif len(app.displays) >= 2:
            self._check_sleep()
        else:
            print("skip sleeping per display: it needs two displays", flush=True)
        app.close_settings()
        self.check(app.window is None and app.page is None, "closing settings closes the window")
        self.check(ConfigStore(app.store.path).load() == app.config, "settings file reads back the same")
        self._check_browser_ends()

    def _check_settings(self) -> None:
        app = self.app
        app.open_settings()
        self.wait(3)
        page = app.page
        self.check(page.ready, f"settings page loaded, desktop: {type(app.desktop).__name__}")
        for tab in ("display", "scene", "guards", "about"):
            self.js(page, f"document.querySelector('[data-tab={tab}]').click()")
            self.wait(0.6)
            self.picture(page, f"settings-{tab}")
        cards = self.js(page, "document.querySelectorAll('.scene-card').length")
        self.check(cards == 8, f"scene cards in settings: {cards}")
        version = self.js(page, "document.getElementById('about-version').textContent")
        self.check(version == app.version, f"version shown: {version}")

    def _check_scenes(self) -> None:
        app, key = self.app, self.app.displays[0].key
        for scene in app.scenes:
            name = json.dumps(scene["name"])
            self.js(app.page, f"[...document.querySelectorAll('.scene-card')].find((c) => c.textContent.includes({name})).click()")
            self.wait(0.3)
            self.check(app.config["monitors"][key]["sceneId"] == scene["id"], f"picking {scene['name']} in settings is saved")
            app.preview(key)
            lit = 0.0
            for _ in range(10):  # Without a graphics card, the first picture can take a few seconds.
                self.wait(1.2)
                lit = self.screen(f"scene-{scene['id']}")  # The page's own snapshot can leave WebGL out.
                if lit > 1:
                    break
            self.check(lit > 1, f"{scene['name']} draws on the display ({lit:.1f}% lit)")

    def _check_browser_ends(self) -> None:
        """Nothing is on screen: the browser must be gone, and come back each time it is needed."""
        app, key = self.app, self.app.displays[0].key
        app.config["globalPaused"] = True
        if app.overlays:
            app.sleep_idle_or_wake()
        self.wait(4)
        browsers = self.memory("waiting")
        self.check(not browsers, f"the browser ends when nothing is on screen: {browsers}")
        for turn in range(1, 5):
            app.preview(key)
            lit = 0.0
            for _ in range(10):
                self.wait(1.2)
                lit = self.screen("screen-again")
                if lit > 1:
                    break
            self.check(lit > 1, f"sleep {turn} after the browser ended draws ({lit:.1f}% lit)")
            app.sleep_idle_or_wake()
            self.wait(1.5)
            self.check(not app.overlays, f"and wake {turn} closes the overlay")
        app.preview(key)  # Woken while the browser still starts.
        self.wait(0.1)
        app.sleep_idle_or_wake()
        app.open_settings()  # Closed while it still loads.
        self.wait(0.1)
        app.close_settings()
        self.wait(3)
        app.open_settings()
        self.wait(3)
        cards = self.js(app.page, "document.querySelectorAll('.scene-card').length")
        self.check(cards == 8, f"settings open again with every scene: {cards}")
        app.close_settings()
        self.wait(4)
        browsers = self.memory("waiting again")
        self.check(not browsers and not app.overlays, f"the browser ends again: {browsers}")

    def _check_whole_desk(self) -> None:
        app = self.app
        remote = ("org.gnome.Mutter.RemoteDesktop", "/org/gnome/Mutter/RemoteDesktop", "org.gnome.Mutter.RemoteDesktop")
        session = dbus_call(*remote, "CreateSession")[0]
        control = (remote[0], session, remote[0] + ".Session")
        dbus_call(*control, "Start")

        def nudge():
            dbus_call(*control, "NotifyPointerMotionRelative", GLib.Variant("(dd)", (40.0, 25.0)))
            self.wait(1.2)

        def asleep():
            return [overlay.shown for overlay in app.overlays.values()]
        nudge()
        self.check(not any(asleep()), f"any input wakes every display: {asleep()}")
        for display in app.displays:
            app.config["monitors"][display.key]["timeoutSeconds"] = 5
        app.toggle_pause()
        self.wait(3)
        self.check(not any(asleep()), "still awake after 3 seconds")
        self.wait(4.5)
        self.check(asleep() == [True] * len(app.displays), f"every display sleeps on its own after 5 seconds: {asleep()}")
        self.wait(6)
        self.check(all(asleep()), "and they stay asleep")
        self.screen("screen-all-asleep")
        nudge()
        self.check(not any(asleep()), f"input wakes them again: {asleep()}")

    def _check_sleep(self) -> None:
        app, (first, second) = self.app, self.app.displays[:2]
        asleep = lambda display: display.key in app.overlays and app.overlays[display.key].shown
        self.screen("screen-first-asleep")
        self.move(first, 0)
        self.move(first, 60)
        self.check(not asleep(first), "moving the pointer wakes the display")

        for display in (first, second):
            app.config["monitors"][display.key]["timeoutSeconds"] = 5
        app.toggle_pause()
        for step in range(10):
            self.move(second, step % 2 * 40)
        self.check(asleep(first) and not asleep(second), "the unused display sleeps while the other one is in use")
        self.screen("screen-second-in-use")
        self.wait(6.5)
        self.check(asleep(second), "the second display sleeps on its own too")
        self.move(second, 90)
        self.move(second, 150)
        self.check(not asleep(second) and asleep(first), "the pointer wakes only the display it is on")
        subprocess.run(["xdotool", "key", "ctrl+shift+alt+s"], check=True)
        self.wait(1)
        self.check(not asleep(first), f"the shortcut wakes everything (registered: {app.desktop.hotkey_registered})")
