using CalmSaver.Services;
using CalmSaver.UI;

namespace CalmSaver;

internal static class Program
{
    [STAThread]
    private static int Main(string[] args)
    {
        if (args.Any(a => string.Equals(a, "--self-test", StringComparison.OrdinalIgnoreCase)))
        {
            return RunSelfTest();
        }

        const string mutexName = @"Local\CalmSaver_SingleInstance_Mutex";
        const string eventName = @"Local\CalmSaver_ShowSettings_Event";

        using var showEvent = new EventWaitHandle(false, EventResetMode.AutoReset, eventName);
        using var mutex = new Mutex(initiallyOwned: true, mutexName, out bool createdNew);

        if (!createdNew)
        {
            showEvent.Set();
            return 0;
        }

        Application.SetUnhandledExceptionMode(UnhandledExceptionMode.CatchException);
        Application.ThreadException += (_, e) => LogCrash("UIThread", e.Exception);
        AppDomain.CurrentDomain.UnhandledException += (_, e) =>
        {
            if (e.ExceptionObject is Exception ex)
            {
                LogCrash("AppDomain", ex);
            }
        };

        ApplicationConfiguration.Initialize();
        bool startMinimized = args.Any(a => string.Equals(a, "--minimized", StringComparison.OrdinalIgnoreCase));
        using var context = new TrayApplicationContext(startMinimized, showEvent);
        Application.Run(context);
        return 0;
    }

    private static void LogCrash(string source, Exception ex)
    {
        try
        {
            const long maxLogBytes = 256 * 1024;
            string dir = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "CalmSaver");
            Directory.CreateDirectory(dir);
            string logPath = Path.Combine(dir, "crash.log");
            string entry = $"[{DateTime.UtcNow:O}] [{source}] {ex}{Environment.NewLine}";
            if (File.Exists(logPath) && new FileInfo(logPath).Length >= maxLogBytes)
            {
                File.WriteAllText(logPath, entry);
            }
            else
            {
                File.AppendAllText(logPath, entry);
            }
        }
        catch
        {
            // Never throw inside a crash logger.
        }
    }

    private static int RunSelfTest()
    {
        var displayService = new DisplayService();
        var displays = displayService.GetDisplays();
        if (displays.Count == 0 || displays.Any(d => d.Width <= 0 || d.Height <= 0))
        {
            Console.Error.WriteLine("SELF-TEST FAIL: Invalid display enumeration.");
            return 1;
        }

        var catalog = new SceneCatalogService();
        var scenes = catalog.LoadScenes();
        if (scenes.Count < 4)
        {
            Console.Error.WriteLine($"SELF-TEST FAIL: Expected at least 4 scenes, found {scenes.Count}.");
            return 2;
        }

        string tempPath = Path.Combine(Path.GetTempPath(), $"calmsaver_selftest_{Guid.NewGuid():N}.json");
        try
        {
            var cfgSvc = new ConfigService(tempPath);
            var cfg = cfgSvc.Load();
            cfg.Monitors[displays[0].MonitorKey] = new Models.MonitorConfig
            {
                TimeoutSeconds = 120,
                SceneId = scenes[0].Id
            };
            cfgSvc.Save(cfg);
            var reloaded = cfgSvc.Load();
            if (!reloaded.Monitors.TryGetValue(displays[0].MonitorKey, out var mon) || mon.TimeoutSeconds != 120)
            {
                Console.Error.WriteLine("SELF-TEST FAIL: Config round-trip mismatch.");
                return 3;
            }
        }
        finally
        {
            if (File.Exists(tempPath)) File.Delete(tempPath);
        }

        var guardService = new ActivityGuardService();
        var guards = guardService.EvaluateGuards(displays, new Models.GuardConfig());
        if (guards.Count != displays.Count)
        {
            Console.Error.WriteLine("SELF-TEST FAIL: Guard count mismatch.");
            return 4;
        }

        Console.WriteLine($"SELF-TEST PASS: {displays.Count} display(s), {scenes.Count} scenes, config round-trip & guards OK.");
        return 0;
    }
}
