using System.Text.Json;
using CalmSaver.Models;

namespace CalmSaver.Services;

public sealed class ConfigService
{
    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        WriteIndented = true,
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase
    };

    private readonly string _configPath;

    public ConfigService(string? customConfigPath = null)
    {
        _configPath = customConfigPath ?? Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
            "CalmSaver",
            "config.json");
    }

    public string ConfigPath => _configPath;

    public bool ConfigExists => File.Exists(_configPath);

    public AppConfig Load()
    {
        try
        {
            if (!File.Exists(_configPath))
            {
                return new AppConfig();
            }

            string json = File.ReadAllText(_configPath);
            var loaded = JsonSerializer.Deserialize<AppConfig>(json, JsonOptions);
            return Normalize(loaded ?? new AppConfig());
        }
        catch
        {
            TryBackupCorruptConfig();
            return new AppConfig();
        }
    }

    public bool Save(AppConfig config)
    {
        string? dir = Path.GetDirectoryName(_configPath);
        string tempPath = _configPath + ".tmp";
        string json = JsonSerializer.Serialize(config, JsonOptions);

        for (int attempt = 0; attempt < 2; attempt++)
        {
            try
            {
                if (!string.IsNullOrEmpty(dir))
                {
                    Directory.CreateDirectory(dir);
                }
                File.WriteAllText(tempPath, json);
                File.Move(tempPath, _configPath, overwrite: true);
                return true;
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
            {
                if (attempt == 0)
                {
                    Thread.Sleep(50);
                }
            }
        }
        return false;
    }

    public static MonitorConfig GetOrCreateMonitorConfig(AppConfig config, string monitorKey)
    {
        if (!config.Monitors.TryGetValue(monitorKey, out var mon))
        {
            mon = new MonitorConfig();
            config.Monitors[monitorKey] = mon;
        }
        return mon;
    }

    public static MonitorConfig NormalizeMonitorConfig(MonitorConfig? raw)
    {
        var m = raw ?? new MonitorConfig();
        m.TimeoutSeconds = Math.Clamp(m.TimeoutSeconds, 5, 14400);
        m.SceneId = string.IsNullOrWhiteSpace(m.SceneId) ? "cartographic-drift" : m.SceneId.Trim();
        m.Overlay ??= new OverlayConfig();
        m.Overlay.Mode = m.Overlay.Mode is "none" or "digital-calendar" or "analog"
            ? m.Overlay.Mode
            : "digital-calendar";
        m.Overlay.Position = m.Overlay.Position is "center" or "bottom-left" or "bottom-right"
            ? m.Overlay.Position
            : "bottom-left";

        var cleanSceneParams = new Dictionary<string, Dictionary<string, double>>(StringComparer.OrdinalIgnoreCase);
        if (m.SceneParams is not null)
        {
            foreach (var sceneKvp in m.SceneParams)
            {
                if (string.IsNullOrWhiteSpace(sceneKvp.Key) || sceneKvp.Value is null)
                {
                    continue;
                }

                var paramDict = new Dictionary<string, double>(StringComparer.OrdinalIgnoreCase);
                foreach (var pKvp in sceneKvp.Value)
                {
                    if (!string.IsNullOrWhiteSpace(pKvp.Key) && double.IsFinite(pKvp.Value))
                    {
                        paramDict[pKvp.Key] = Math.Clamp(pKvp.Value, 0.0, 2.0);
                    }
                }
                cleanSceneParams[sceneKvp.Key] = paramDict;
            }
        }
        m.SceneParams = cleanSceneParams;
        return m;
    }

    private static AppConfig Normalize(AppConfig cfg)
    {
        cfg.FadeInMs = Math.Clamp(cfg.FadeInMs, 100, 3000);
        cfg.FadeOutMs = Math.Clamp(cfg.FadeOutMs, 50, 1500);
        cfg.TargetFps = cfg.TargetFps is 0 or 30 or 60 ? cfg.TargetFps : 30;
        cfg.RenderScale = !double.IsFinite(cfg.RenderScale) || cfg.RenderScale <= 0.0
            ? 0.0
            : Math.Clamp(cfg.RenderScale, 0.5, 1.0);
        cfg.Guards ??= new GuardConfig();
        cfg.Monitors ??= new Dictionary<string, MonitorConfig>(StringComparer.OrdinalIgnoreCase);

        var normalizedMonitors = new Dictionary<string, MonitorConfig>(StringComparer.OrdinalIgnoreCase);
        foreach (var kvp in cfg.Monitors)
        {
            normalizedMonitors[kvp.Key] = NormalizeMonitorConfig(kvp.Value);
        }

        cfg.Monitors = normalizedMonitors;
        return cfg;
    }

    private void TryBackupCorruptConfig()
    {
        try
        {
            if (File.Exists(_configPath))
            {
                File.Copy(_configPath, _configPath + ".corrupt", overwrite: true);
            }
        }
        catch
        {
            // Ignore backup errors cleanly.
        }
    }
}
