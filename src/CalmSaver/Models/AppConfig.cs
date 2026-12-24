using System.Text.Json.Serialization;

namespace CalmSaver.Models;

public sealed class AppConfig
{
    public bool StartWithWindows { get; set; } = false;
    public bool StartMinimizedToTray { get; set; } = true;
    public int FadeInMs { get; set; } = 600;
    public int FadeOutMs { get; set; } = 180;
    public bool GlobalPaused { get; set; } = false;
    public bool HotkeyEnabled { get; set; } = true;
    public int TargetFps { get; set; } = 30;
    public double RenderScale { get; set; } = 0.0;
    public GuardConfig Guards { get; set; } = new();
    public Dictionary<string, MonitorConfig> Monitors { get; set; } = new(StringComparer.OrdinalIgnoreCase);

    public AppConfig DeepClone()
    {
        var clone = new AppConfig
        {
            StartWithWindows = StartWithWindows,
            StartMinimizedToTray = StartMinimizedToTray,
            FadeInMs = FadeInMs,
            FadeOutMs = FadeOutMs,
            GlobalPaused = GlobalPaused,
            HotkeyEnabled = HotkeyEnabled,
            TargetFps = TargetFps,
            RenderScale = RenderScale,
            Guards = new GuardConfig
            {
                PauseOnFullscreenApp = Guards.PauseOnFullscreenApp,
                PauseOnMediaPlaying = Guards.PauseOnMediaPlaying,
                PauseOnPresentation = Guards.PauseOnPresentation,
                PauseOnActiveCall = Guards.PauseOnActiveCall,
                PauseOnScreenShare = Guards.PauseOnScreenShare
            },
            Monitors = new Dictionary<string, MonitorConfig>(StringComparer.OrdinalIgnoreCase)
        };

        foreach (var kvp in Monitors)
        {
            clone.Monitors[kvp.Key] = kvp.Value.DeepClone();
        }
        return clone;
    }
}

public sealed class GuardConfig
{
    public bool PauseOnFullscreenApp { get; set; } = true;
    public bool PauseOnMediaPlaying { get; set; } = true;
    public bool PauseOnPresentation { get; set; } = true;
    public bool PauseOnActiveCall { get; set; } = true;
    public bool PauseOnScreenShare { get; set; } = true;
}

public sealed class MonitorConfig
{
    public bool Enabled { get; set; } = true;
    public int TimeoutSeconds { get; set; } = 300;
    public bool UseSecondsUnit { get; set; } = false;
    public string SceneId { get; set; } = "cartographic-drift";
    public OverlayConfig Overlay { get; set; } = new();
    public Dictionary<string, Dictionary<string, double>> SceneParams { get; set; } = new(StringComparer.OrdinalIgnoreCase);

    public Dictionary<string, double> GetOrCreateParamsForScene(string sceneId)
    {
        if (!SceneParams.TryGetValue(sceneId, out var dict))
        {
            dict = new Dictionary<string, double>(StringComparer.OrdinalIgnoreCase);
            SceneParams[sceneId] = dict;
        }
        return dict;
    }

    public MonitorConfig DeepClone()
    {
        var clone = new MonitorConfig
        {
            Enabled = Enabled,
            TimeoutSeconds = TimeoutSeconds,
            UseSecondsUnit = UseSecondsUnit,
            SceneId = SceneId,
            Overlay = new OverlayConfig
            {
                Mode = Overlay.Mode,
                Position = Overlay.Position,
                Use24Hour = Overlay.Use24Hour,
                ShowSeconds = Overlay.ShowSeconds,
                PixelDrift = Overlay.PixelDrift
            },
            SceneParams = new Dictionary<string, Dictionary<string, double>>(StringComparer.OrdinalIgnoreCase)
        };

        foreach (var kvp in SceneParams)
        {
            clone.SceneParams[kvp.Key] = new Dictionary<string, double>(kvp.Value, StringComparer.OrdinalIgnoreCase);
        }
        return clone;
    }
}

public sealed class OverlayConfig
{
    /// <summary>Supported modes: "none", "digital-calendar", "analog".</summary>
    public string Mode { get; set; } = "digital-calendar";

    /// <summary>Supported positions: "center", "bottom-left", "bottom-right".</summary>
    public string Position { get; set; } = "bottom-left";

    public bool Use24Hour { get; set; } = true;
    public bool ShowSeconds { get; set; } = false;
    public bool PixelDrift { get; set; } = true;
}

public sealed record DisplaySnapshot(
    [property: JsonPropertyName("deviceName")] string DeviceName,
    [property: JsonPropertyName("monitorKey")] string MonitorKey,
    [property: JsonPropertyName("index")] int Index,
    [property: JsonPropertyName("friendlyName")] string FriendlyName,
    [property: JsonPropertyName("isPrimary")] bool IsPrimary,
    [property: JsonPropertyName("x")] int X,
    [property: JsonPropertyName("y")] int Y,
    [property: JsonPropertyName("width")] int Width,
    [property: JsonPropertyName("height")] int Height,
    [property: JsonPropertyName("refreshHz")] int RefreshHz,
    [property: JsonPropertyName("state")] string State,
    [property: JsonPropertyName("idleSeconds")] int IdleSeconds,
    [property: JsonPropertyName("timeoutSeconds")] int TimeoutSeconds,
    [property: JsonPropertyName("blockReason")] string? BlockReason);
