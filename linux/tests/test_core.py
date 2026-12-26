import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parents[1]))
from calmsaver.core import (ConfigStore, Display, IdleTracker, Player, Rect, Window, fullscreen_displays, load_scenes,
                            media_displays, newer_version, normalize_config, normalize_monitor)

MAIN = Display("MAIN", 1, "Main", True, Rect(0, 0, 2560, 1440), 60)
SIDE = Display("SIDE", 2, "Side", False, Rect(2560, 0, 1920, 1080), 60)
DISPLAYS = [MAIN, SIDE]


def config(timeout=10, **changes):
    return normalize_config({"monitors": {key: {"timeoutSeconds": timeout} for key in ("MAIN", "SIDE")}, **changes})


class Tracker(IdleTracker):
    def at(self, ms, x=500, cursor_key="MAIN", count=0, cfg=None, **more):
        return self.update(ms, DISPLAYS, cfg or config(), (x, 500), cursor_key, "MAIN", count, **more)


def keys(displays):
    return [display.key for display in displays]


class IdleTests(unittest.TestCase):
    def test_typing_on_main_sleeps_only_the_side_display(self):
        tracker = Tracker()
        tracker.at(0)
        tracker.at(9_000, count=1)
        self.assertEqual(keys(tracker.at(11_000, count=2).to_sleep), ["SIDE"])

    def test_moving_the_pointer_wakes_only_that_display(self):
        tracker = Tracker()
        tracker.at(0)
        self.assertEqual(len(tracker.at(10_000).to_sleep), 2)
        self.assertEqual(keys(tracker.at(12_000, x=3000, cursor_key="SIDE").to_wake), ["SIDE"])
        self.assertEqual(tracker.sleeping, {"MAIN"})

    def test_slow_pointer_movement_is_not_lost(self):
        tracker = Tracker()
        tracker.at(0)
        tracker.at(10_000)
        self.assertEqual(tracker.at(12_000, x=503).to_wake, [])
        self.assertEqual(tracker.at(12_150, x=506).to_wake, [])
        self.assertEqual(keys(tracker.at(12_300, x=509).to_wake), ["MAIN"])

    def test_blocked_display_stays_awake_and_says_why(self):
        tracker = Tracker()
        tracker.at(0)
        tracker.at(11_000)
        result = tracker.at(12_000, block_reasons={"SIDE": "Media playing"})
        self.assertEqual(keys(result.to_wake), ["SIDE"])
        self.assertEqual((result.snapshots[1]["state"], result.snapshots[1]["blockReason"]), ("blocked", "Media playing"))

    def test_forced_sleep_ignores_the_click_that_started_it(self):
        tracker = Tracker()
        tracker.at(0)
        tracker.force_sleep_idle(DISPLAYS, config(), "MAIN", 1_000)
        self.assertEqual(keys(tracker.at(1_000).to_sleep), ["SIDE"])
        self.assertEqual(tracker.at(1_500, x=3000, cursor_key="SIDE").to_wake, [])
        self.assertEqual(keys(tracker.at(2_500, x=3100, cursor_key="SIDE").to_wake), ["SIDE"])

    def test_paused_and_disabled_displays_never_sleep(self):
        tracker = Tracker()
        paused = config(globalPaused=True)
        tracker.at(0, cfg=paused)
        self.assertEqual(tracker.at(60_000, cfg=paused).to_sleep, [])
        disabled = config()
        disabled["monitors"]["SIDE"]["enabled"] = False
        self.assertEqual(keys(tracker.at(90_000, cfg=disabled).to_sleep), ["MAIN"])

    def test_whole_desk_mode_wakes_every_display_on_any_input(self):
        tracker = IdleTracker()
        step = lambda ms, count: tracker.update(ms, DISPLAYS, config(), None, None, None, count, whole_desk=True)
        step(0, 0)
        self.assertEqual(len(step(10_000, 0).to_sleep), 2)
        self.assertEqual(len(step(12_000, 1).to_wake), 2)


class WindowTests(unittest.TestCase):
    def test_media_counts_only_where_its_window_can_be_seen(self):
        player = Player(7, "vlc", "A film")
        film = Window(7, "vlc", "A film", Rect(2700, 100, 800, 600))
        editor = Window(1, "code", "Notes", Rect(100, 100, 800, 600))
        cover = Window(1, "code", "Notes", Rect(2690, 90, 820, 620))
        self.assertEqual(media_displays([player], [editor, film], DISPLAYS), {"SIDE"})
        self.assertEqual(media_displays([player], [cover, film], DISPLAYS), set(), "covered")
        self.assertEqual(media_displays([player], [editor], DISPLAYS), set(), "minimized")

    def test_browser_window_with_the_title_wins(self):
        talk = Window(3, "Google-chrome", "A talk - YouTube", Rect(0, 0, 900, 700))
        news = Window(3, "Google-chrome", "News", Rect(2600, 0, 900, 700))
        self.assertEqual(media_displays([Player(3, "chrome", "A talk")], [talk, news], DISPLAYS), {"MAIN"})
        self.assertEqual(media_displays([Player(3, "chrome", "Hidden tab")], [talk, news], DISPLAYS), {"MAIN", "SIDE"})
        self.assertEqual(media_displays([Player(99, "chrome", "A talk")], [talk, news], DISPLAYS), {"MAIN"}, "sandboxed app")

    def test_fullscreen(self):
        self.assertEqual(fullscreen_displays([Window(1, "game", "", SIDE.rect, True), Window(2, "code", "", MAIN.rect)], DISPLAYS), {"SIDE"})


class FileTests(unittest.TestCase):
    def test_settings_are_repaired_and_kept(self):
        with tempfile.TemporaryDirectory() as folder:
            store = ConfigStore(Path(folder) / "sub" / "config.json")
            self.assertEqual(store.load(), normalize_config())
            saved = config()
            saved["monitors"]["MAIN"]["sceneParams"] = {"shoreline": {"density": 0.72}}
            self.assertTrue(store.save(saved))
            self.assertEqual(store.load(), saved)

            store.path.write_text(json.dumps({"targetFps": 45, "fadeInMs": 9, "globalPaused": "yes", "monitors": {
                "MAIN": {"timeoutSeconds": 1, "sceneId": " ", "overlay": {"mode": "x"}, "sceneParams": {"a": {"b": 9, "c": "d"}}}}}))
            repaired = store.load()
            main = repaired["monitors"]["MAIN"]
            self.assertEqual((repaired["targetFps"], repaired["fadeInMs"], repaired["globalPaused"]), (30, 100, False))
            self.assertEqual((main["timeoutSeconds"], main["sceneId"], main["overlay"]["mode"]), (5, "cartographic-drift", "digital-calendar"))
            self.assertEqual(main["sceneParams"], {"a": {"b": 2.0}})

            store.path.write_text("{ broken")
            self.assertEqual(store.load(), normalize_config())
            self.assertTrue(store.path.with_suffix(".json.corrupt").exists())

    def test_all_shipped_scenes_load(self):
        folder = Path(__file__).parents[2] / "src" / "CalmSaver" / "Web" / "scenes"
        self.assertEqual([scene["id"] for scene in load_scenes(folder)], [
            "cartographic-drift", "elevation-horizon", "scanning-ribbons", "silken-interference",
            "shoreline", "low-sun", "rain-on-still-water", "moon-over-water"])

    def test_update_check_needs_a_linux_download(self):
        def release(tag, *names, draft=False):
            return {"tag_name": tag, "draft": draft, "assets": [{"name": name} for name in names]}
        releases = [release("v0.3.0", "a.deb", draft=True), release("v0.2.0", "win.zip"),
                    release("v0.1.10", "calmsaver_0.1.10_all.deb"), release("nightly", "linux.tar.gz")]
        self.assertEqual(newer_version(releases, "0.1.9"), "0.1.10")
        self.assertIsNone(newer_version(releases, "0.1.10"))

    def test_monitor_defaults(self):
        self.assertTrue(normalize_monitor()["enabled"])


if __name__ == "__main__":
    unittest.main()
