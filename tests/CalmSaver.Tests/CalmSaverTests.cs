using CalmSaver.Models;
using CalmSaver.Services;
using Xunit;

namespace CalmSaver.Tests;

public sealed class CalmSaverTests
{
    private static List<DisplayInfo> TwoDisplays() =>
    [
        new DisplayInfo(@"\\.\DISPLAY1", "MON_KEY_1", 1, "Primary 27\"", true, 0, 0, 2560, 1440, 75),
        new DisplayInfo(@"\\.\DISPLAY2", "MON_KEY_2", 2, "Side 24\"", false, 2560, 0, 1920, 1080, 60)
    ];

    private static AppConfig DefaultTwoMonitorConfig(int timeoutSec = 10)
    {
        var cfg = new AppConfig();
        cfg.Monitors["MON_KEY_1"] = new MonitorConfig { Enabled = true, TimeoutSeconds = timeoutSec };
        cfg.Monitors["MON_KEY_2"] = new MonitorConfig { Enabled = true, TimeoutSeconds = timeoutSec };
        return cfg;
    }

    [Theory]
    [InlineData("0.1.1", null)]
    [InlineData("0.1.0", "0.1.1")]
    [InlineData("0.0.9", "0.1.1")]
    public void FindNewer_PicksHighestPublishedVersion(string current, string? expected)
    {
        const string json = """
            [
              { "tag_name": "v0.3.0", "draft": true },
              { "tag_name": "nightly", "draft": false },
              { "tag_name": "v0.1.0", "draft": false, "prerelease": true },
              { "tag_name": "v0.1.1", "draft": false, "prerelease": true }
            ]
            """;

        Assert.Equal(expected, UpdateService.FindNewer(json, Version.Parse(current))?.ToString());
    }

    [Fact]
    public void MultiMonitor_TypingOnDisplay1_SleepsOnlyDisplay2()
    {
        var tracker = new IdleTracker();
        var displays = TwoDisplays();
        var cfg = DefaultTwoMonitorConfig(timeoutSec: 10);
        var guards = new Dictionary<string, string?>();
        long t0 = 1_000_000;

        tracker.Update(new IdleTickInput(t0, displays, cfg, 500, 500, "MON_KEY_1", "MON_KEY_1", 100, guards));

        for (int sec = 3; sec <= 12; sec += 3)
        {
            var tick = tracker.Update(new IdleTickInput(
                t0 + sec * 1000L,
                displays,
                cfg,
                500,
                500,
                "MON_KEY_1",
                "MON_KEY_1",
                (uint)(100 + sec),
                guards));

            if (sec < 10)
            {
                Assert.Empty(tick.DisplaysToSleep);
            }
            else if (sec == 12)
            {
                Assert.Single(tick.DisplaysToSleep);
                Assert.Equal("MON_KEY_2", tick.DisplaysToSleep[0].MonitorKey);
                Assert.False(tracker.IsSleeping("MON_KEY_1"));
                Assert.True(tracker.IsSleeping("MON_KEY_2"));
            }
        }
    }

    [Fact]
    public void CursorMovesIntoSleepingMonitor_WakesOnlyThatMonitor()
    {
        var tracker = new IdleTracker();
        var displays = TwoDisplays();
        var cfg = DefaultTwoMonitorConfig(timeoutSec: 10);
        var guards = new Dictionary<string, string?>();
        long t0 = 1_000_000;

        tracker.Update(new IdleTickInput(t0, displays, cfg, 500, 500, "MON_KEY_1", "MON_KEY_1", 100, guards));
        tracker.Update(new IdleTickInput(t0 + 11_000, displays, cfg, 500, 500, "MON_KEY_1", "MON_KEY_1", 100, guards));

        Assert.True(tracker.IsSleeping("MON_KEY_1"));
        Assert.True(tracker.IsSleeping("MON_KEY_2"));

        var wakeTick = tracker.Update(new IdleTickInput(
            t0 + 12_000,
            displays,
            cfg,
            3000,
            400,
            "MON_KEY_2",
            "MON_KEY_2",
            200,
            guards));

        Assert.Single(wakeTick.DisplaysToWake);
        Assert.Equal("MON_KEY_2", wakeTick.DisplaysToWake[0].MonitorKey);
        Assert.False(tracker.IsSleeping("MON_KEY_2"));
        Assert.True(tracker.IsSleeping("MON_KEY_1"));
    }

    [Fact]
    public void GuardBlock_WakesSleepingMonitorAndReportsReason()
    {
        var tracker = new IdleTracker();
        var displays = TwoDisplays();
        var cfg = DefaultTwoMonitorConfig(timeoutSec: 10);
        var guards = new Dictionary<string, string?>();
        long t0 = 1_000_000;

        tracker.Update(new IdleTickInput(t0, displays, cfg, 500, 500, "MON_KEY_1", "MON_KEY_1", 100, guards));
        tracker.Update(new IdleTickInput(t0 + 11_000, displays, cfg, 500, 500, "MON_KEY_1", "MON_KEY_1", 100, guards));
        Assert.True(tracker.IsSleeping("MON_KEY_2"));

        guards["MON_KEY_2"] = "Fullscreen app";
        var blockedTick = tracker.Update(new IdleTickInput(
            t0 + 12_000,
            displays,
            cfg,
            500,
            500,
            "MON_KEY_1",
            "MON_KEY_1",
            100,
            guards));

        Assert.Contains(blockedTick.DisplaysToWake, d => d.MonitorKey == "MON_KEY_2");
        var d2Snap = blockedTick.Snapshots.Single(s => s.MonitorKey == "MON_KEY_2");
        Assert.Equal("blocked", d2Snap.State);
        Assert.Equal("Fullscreen app", d2Snap.BlockReason);
    }

    [Fact]
    public void ForcePreview_RespectsGracePeriodBeforeWakingOnMouseMove()
    {
        var tracker = new IdleTracker();
        var displays = TwoDisplays().Take(1).ToList();
        var cfg = DefaultTwoMonitorConfig(timeoutSec: 300);
        var guards = new Dictionary<string, string?>();
        long t0 = 1_000_000;

        tracker.Update(new IdleTickInput(t0, displays, cfg, 500, 500, "MON_KEY_1", "MON_KEY_1", 100, guards));
        tracker.ForcePreview("MON_KEY_1", t0, graceMs: 450);

        var duringGrace = tracker.Update(new IdleTickInput(
            t0 + 200,
            displays,
            cfg,
            530,
            520,
            "MON_KEY_1",
            "MON_KEY_1",
            101,
            guards));

        Assert.Single(duringGrace.DisplaysToSleep);
        Assert.True(tracker.IsSleeping("MON_KEY_1"));

        var afterGrace = tracker.Update(new IdleTickInput(
            t0 + 600,
            displays,
            cfg,
            570,
            540,
            "MON_KEY_1",
            "MON_KEY_1",
            102,
            guards));

        Assert.Single(afterGrace.DisplaysToWake);
        Assert.False(tracker.IsSleeping("MON_KEY_1"));
    }

    [Fact]
    public void NaturalIdleSleep_StaysAsleepThroughSettleGraceThenWakesOnMouseMove()
    {
        var tracker = new IdleTracker();
        var displays = TwoDisplays().Take(1).ToList();
        var cfg = DefaultTwoMonitorConfig(timeoutSec: 10);
        var guards = new Dictionary<string, string?>();
        long t0 = 1_000_000;

        tracker.Update(new IdleTickInput(t0, displays, cfg, 500, 500, "MON_KEY_1", "MON_KEY_1", 100, guards));

        var sleepTick = tracker.Update(new IdleTickInput(
            t0 + 10_000,
            displays,
            cfg,
            500,
            500,
            "MON_KEY_1",
            "MON_KEY_1",
            100,
            guards));

        Assert.Single(sleepTick.DisplaysToSleep);
        Assert.True(tracker.IsSleeping("MON_KEY_1"));

        var duringGrace = tracker.Update(new IdleTickInput(
            t0 + 10_250,
            displays,
            cfg,
            520,
            515,
            "MON_KEY_1",
            "MON_KEY_1",
            101,
            guards));

        Assert.Empty(duringGrace.DisplaysToWake);
        Assert.True(tracker.IsSleeping("MON_KEY_1"));

        var afterGrace = tracker.Update(new IdleTickInput(
            t0 + 10_750,
            displays,
            cfg,
            560,
            540,
            "MON_KEY_1",
            "MON_KEY_1",
            102,
            guards));

        Assert.Single(afterGrace.DisplaysToWake);
        Assert.False(tracker.IsSleeping("MON_KEY_1"));
    }

    [Fact]
    public void NaturalIdleSleep_RemainsAsleepWhenSleepingMonitorHasNoExternalGuardBlock()
    {
        var tracker = new IdleTracker();
        var displays = TwoDisplays();
        var cfg = DefaultTwoMonitorConfig(timeoutSec: 10);
        var guards = new Dictionary<string, string?>();
        long t0 = 1_000_000;

        tracker.Update(new IdleTickInput(t0, displays, cfg, 500, 500, "MON_KEY_1", "MON_KEY_1", 100, guards));
        tracker.Update(new IdleTickInput(t0 + 10_000, displays, cfg, 500, 500, "MON_KEY_1", "MON_KEY_1", 100, guards));

        var sleepingSet = tracker.GetSleepingMonitors();
        Assert.Contains("MON_KEY_1", sleepingSet);
        Assert.Contains("MON_KEY_2", sleepingSet);

        for (int i = 1; i <= 5; i++)
        {
            var tick = tracker.Update(new IdleTickInput(
                t0 + 10_000 + i * 1000L,
                displays,
                cfg,
                500,
                500,
                "MON_KEY_1",
                "MON_KEY_1",
                100,
                guards));

            Assert.Empty(tick.DisplaysToWake);
            Assert.Empty(tick.DisplaysToSleep);
            Assert.True(tracker.IsSleeping("MON_KEY_1"));
            Assert.True(tracker.IsSleeping("MON_KEY_2"));
        }
    }

    [Fact]
    public void SlowMouseMovementAcrossTicks_AccumulatesAndWakesCursorMonitor()
    {
        var tracker = new IdleTracker();
        var displays = TwoDisplays();
        var cfg = DefaultTwoMonitorConfig(timeoutSec: 10);
        var guards = new Dictionary<string, string?>();
        long t0 = 1_000_000;

        // Focused window is on Monitor 1, cursor moves slowly 3 px/tick on Monitor 2.
        tracker.Update(new IdleTickInput(t0, displays, cfg, 3000, 500, "MON_KEY_2", "MON_KEY_1", 100, guards));

        // Let both monitors sleep after 11s without input.
        tracker.Update(new IdleTickInput(t0 + 11_000, displays, cfg, 3000, 500, "MON_KEY_2", "MON_KEY_1", 100, guards));
        Assert.True(tracker.IsSleeping("MON_KEY_1"));
        Assert.True(tracker.IsSleeping("MON_KEY_2"));

        // Move 3 px three times (total 9 px > 6 px threshold) after settle grace.
        tracker.Update(new IdleTickInput(t0 + 12_000, displays, cfg, 3003, 500, "MON_KEY_2", "MON_KEY_1", 101, guards));
        tracker.Update(new IdleTickInput(t0 + 12_150, displays, cfg, 3006, 500, "MON_KEY_2", "MON_KEY_1", 102, guards));
        var wakeTick = tracker.Update(new IdleTickInput(t0 + 12_300, displays, cfg, 3009, 500, "MON_KEY_2", "MON_KEY_1", 103, guards));

        Assert.Single(wakeTick.DisplaysToWake);
        Assert.Equal("MON_KEY_2", wakeTick.DisplaysToWake[0].MonitorKey);
        Assert.False(tracker.IsSleeping("MON_KEY_2"));
        Assert.True(tracker.IsSleeping("MON_KEY_1"));
    }

    [Fact]
    public void ConfigService_RoundTripsBacksUpCorruptAndNormalizesIncoming()
    {
        string tempPath = Path.Combine(Path.GetTempPath(), $"calmsaver_cfg_{Guid.NewGuid():N}.json");
        try
        {
            var svc = new ConfigService(tempPath);
            var cfg = svc.Load();
            var mon = ConfigService.GetOrCreateMonitorConfig(cfg, "MON_KEY_2");
            mon.SceneId = "scanning-ribbons";
            mon.TimeoutSeconds = 42;
            mon.Overlay.Mode = "analog";
            mon.Overlay.Use24Hour = false;
            mon.GetOrCreateParamsForScene("scanning-ribbons")["density"] = 0.72;
            Assert.True(svc.Save(cfg));

            var reloaded = svc.Load();
            Assert.True(reloaded.Monitors.TryGetValue("MON_KEY_2", out var m2));
            Assert.Equal("scanning-ribbons", m2.SceneId);
            Assert.Equal(42, m2.TimeoutSeconds);
            Assert.Equal("analog", m2.Overlay.Mode);
            Assert.False(m2.Overlay.Use24Hour);
            Assert.Equal(0.72, m2.SceneParams["scanning-ribbons"]["density"], 3);

            var dirty = new MonitorConfig
            {
                TimeoutSeconds = 999999,
                SceneId = "   ",
                Overlay = null!,
                SceneParams = new Dictionary<string, Dictionary<string, double>>
                {
                    ["cartographic-drift"] = new() { ["speed"] = double.NaN, ["density"] = 99.0 }
                }
            };
            var normalized = ConfigService.NormalizeMonitorConfig(dirty);
            Assert.Equal(14400, normalized.TimeoutSeconds);
            Assert.Equal("cartographic-drift", normalized.SceneId);
            Assert.NotNull(normalized.Overlay);
            Assert.False(normalized.SceneParams["cartographic-drift"].ContainsKey("speed"));
            Assert.Equal(2.0, normalized.SceneParams["cartographic-drift"]["density"]);

            File.WriteAllText(tempPath, "{ invalid json");
            var fallback = svc.Load();
            Assert.NotNull(fallback.Monitors);
            Assert.True(File.Exists(tempPath + ".corrupt"));
        }
        finally
        {
            if (File.Exists(tempPath)) File.Delete(tempPath);
            if (File.Exists(tempPath + ".corrupt")) File.Delete(tempPath + ".corrupt");
        }
    }

    [Theory]
    [InlineData("music.youtube.com-1!App", "Song", "")] // installed web app, minimized
    [InlineData("vlc.exe", "Film", "SIDE")]
    [InlineData("Chrome.Profile 1", "A talk", "MAIN,SIDE")] // window with the title, plus picture-in-picture
    [InlineData("Chrome", "Title of a hidden tab", "MAIN,OTHER,SIDE")]
    [InlineData("SomePlayer", "Unusual name", "OTHER")] // unknown app, found by title
    [InlineData("SomePlayer", "Nowhere to be seen", "")]
    public void MediaWindowMatcher_KeepsOnlyDisplaysShowingThePlayerAwake(string appId, string title, string expected)
    {
        List<MediaWindow> windows =
        [
            new("music.youtube.com-1!App", "msedge", 1, "Song - YouTube Music", false, null),
            new("MSEdge", "msedge", 1, "Mail", false, "MAIN"),
            new(null, "vlc", 2, "Film - VLC media player", false, "SIDE"),
            new(null, "chrome", 3, "A talk - YouTube", false, "MAIN"),
            new(null, "chrome", 3, "News", false, "OTHER"),
            new(null, "chrome", 3, "Picture in picture", true, "SIDE"),
            new(null, "odd", 4, "Unusual name", false, "OTHER")
        ];

        var monitors = MediaWindowMatcher.FindMonitors([new MediaSession(appId, title)], windows);

        Assert.Equal(expected, string.Join(",", monitors.Order()));
    }

    [Fact]
    public void ActivityGuard_RejectsStalePreBootAndExitedNonPackagedMicSessions()
    {
        var running = new HashSet<string>(StringComparer.OrdinalIgnoreCase) { "Teams", "chrome" };
        long bootTime = 1_000_000_000L;

        // Pre-boot crash entry with Stop == 0 must be ignored.
        Assert.False(ActivityGuardService.IsActiveCapabilitySession(
            startFileTime: bootTime - 500,
            stopFileTime: 0,
            bootFileTime: bootTime,
            isNonPackaged: true,
            subKeyName: "C:#Program Files#Teams.exe",
            runningProcessNames: running));

        // NonPackaged post-boot entry whose exe is not running must be ignored.
        Assert.False(ActivityGuardService.IsActiveCapabilitySession(
            startFileTime: bootTime + 500,
            stopFileTime: 0,
            bootFileTime: bootTime,
            isNonPackaged: true,
            subKeyName: "C:#Tools#discord.exe",
            runningProcessNames: running));

        // Running NonPackaged post-boot app with Stop == 0 is active.
        Assert.True(ActivityGuardService.IsActiveCapabilitySession(
            startFileTime: bootTime + 500,
            stopFileTime: 0,
            bootFileTime: bootTime,
            isNonPackaged: true,
            subKeyName: "C:#Program Files#Teams.exe",
            runningProcessNames: running));

        // Stopped session is never active.
        Assert.False(ActivityGuardService.IsActiveCapabilitySession(
            startFileTime: bootTime + 500,
            stopFileTime: bootTime + 800,
            bootFileTime: bootTime,
            isNonPackaged: true,
            subKeyName: "C:#Program Files#Teams.exe",
            runningProcessNames: running));
    }

    [Fact]
    public void SceneCatalogService_LoadsAllShippedScenes()
    {
        var scenes = new SceneCatalogService().LoadScenes();

        Assert.Equal(
            ["cartographic-drift", "elevation-horizon", "scanning-ribbons", "silken-interference",
             "shoreline", "low-sun", "rain-on-still-water", "moon-over-water"],
            scenes.Select(s => s.Id).ToArray());
        Assert.All(scenes, s => Assert.Equal(5, s.Parameters.Count));
    }

    [Fact]
    public void SceneCatalogService_LoadsValidScenesInCuratedOrder()
    {
        string tempDir = Path.Combine(Path.GetTempPath(), $"calmsaver_scenes_{Guid.NewGuid():N}");
        try
        {
            string[] valid = ["silken-interference", "cartographic-drift", "scanning-ribbons", "elevation-horizon"];
            foreach (var id in valid)
            {
                string dir = Path.Combine(tempDir, id);
                Directory.CreateDirectory(dir);
                File.WriteAllText(Path.Combine(dir, "manifest.json"),
                    $$"""{"id":"{{id}}","name":"{{id}}","description":"d","category":"c","shaderFile":"shader.glsl","parameters":[]}""");
                File.WriteAllText(Path.Combine(dir, "shader.glsl"), "void main() {}");
            }

            string brokenDir = Path.Combine(tempDir, "broken-missing-shader");
            Directory.CreateDirectory(brokenDir);
            File.WriteAllText(Path.Combine(brokenDir, "manifest.json"),
                """{"id":"broken","name":"broken","description":"d","category":"c","shaderFile":"shader.glsl","parameters":[]}""");

            var catalog = new SceneCatalogService(tempDir);
            var scenes = catalog.LoadScenes();
            Assert.Equal(4, scenes.Count);
            Assert.Equal(
                ["cartographic-drift", "elevation-horizon", "scanning-ribbons", "silken-interference"],
                scenes.Select(s => s.Id).ToArray());
        }
        finally
        {
            if (Directory.Exists(tempDir)) Directory.Delete(tempDir, recursive: true);
        }
    }
}
