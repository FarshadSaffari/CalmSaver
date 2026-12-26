using System.Diagnostics;
using System.Text.Json;
using CalmSaver.Models;
using CalmSaver.Native;
using CalmSaver.Services;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

namespace CalmSaver.UI;

internal sealed class SettingsForm : Form
{
    private static readonly JsonSerializerOptions JsonOpts = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase
    };

    // The page sends only a key, so it can never make the app open any other address.
    private static readonly Dictionary<string, string> Links = new()
    {
        ["website"] = "https://www.farshad-saffari.com/",
        ["about"] = "https://www.farshad-saffari.com/index.php/aboutme/",
        ["project"] = "https://www.farshad-saffari.com/index.php/portfolio/calmsaver/",
        ["source"] = "https://github.com/FarshadSaffari/CalmSaver",
        ["releases"] = "https://github.com/FarshadSaffari/CalmSaver/releases"
    };

    private readonly WebView2 _webView;
    private readonly Func<object> _stateSnapshotProvider;
    private bool _isReady;

    public event Action<string, MonitorConfig>? MonitorConfigUpdated;
    public event Action<int, bool>? ApplyTimeoutToAllRequested;
    public event Action<MonitorConfig>? ApplyStyleToAllRequested;
    public event Action<GuardConfig>? GuardsUpdated;
    public event Action<bool, bool, bool, int, int, int, double>? GeneralUpdated;
    public event Action<string>? PreviewDisplayRequested;
    public event Action? SleepIdleRequested;
    public event Action? IdentifyRequested;
    public event Action? RefreshDisplaysRequested;
    public event Action? TogglePauseRequested;
    public event Action? BrowserProcessExited;

    public SettingsForm(Icon appIcon, Func<object> stateSnapshotProvider)
    {
        _stateSnapshotProvider = stateSnapshotProvider;

        Text = "CalmSaver";
        Icon = appIcon;
        StartPosition = FormStartPosition.CenterScreen;
        BackColor = Color.FromArgb(14, 15, 16);

        float dpiScale = Math.Clamp(DeviceDpi / 96f, 1.0f, 3.0f);
        Rectangle workArea = Screen.PrimaryScreen?.WorkingArea ?? new Rectangle(0, 0, 1920, 1080);
        int targetW = Math.Min((int)(1080 * dpiScale), workArea.Width - 40);
        int targetH = Math.Min((int)(720 * dpiScale), workArea.Height - 40);
        int minW = Math.Min((int)(920 * dpiScale), targetW);
        int minH = Math.Min((int)(620 * dpiScale), targetH);
        Size = new Size(Math.Max(640, targetW), Math.Max(480, targetH));
        MinimumSize = new Size(Math.Max(640, minW), Math.Max(480, minH));

        _webView = new WebView2
        {
            Dock = DockStyle.Fill,
            DefaultBackgroundColor = Color.FromArgb(14, 15, 16)
        };
        Controls.Add(_webView);

        Load += (_, _) => ApplyDarkTitleBar();
        Shown += (_, _) => PostMessage(new { type = "resumePreview" });
        VisibleChanged += (_, _) =>
        {
            if (Visible && _isReady)
            {
                PushState();
                PostMessage(new { type = "resumePreview" });
            }
        };

        FormClosing += (_, e) =>
        {
            if (e.CloseReason == CloseReason.UserClosing)
            {
                e.Cancel = true;
                PostMessage(new { type = "pausePreview" });
                Hide();
            }
        };

        _ = InitializeWebViewAsync();
    }

    public void BringToFrontAndFocus()
    {
        if (!Visible)
        {
            Show();
        }
        if (WindowState == FormWindowState.Minimized)
        {
            WindowState = FormWindowState.Normal;
        }
        Activate();
        BringToFront();
        PushState();
        PostMessage(new { type = "resumePreview" });
    }

    public void PushState()
    {
        if (!_isReady || !Visible || IsDisposed)
        {
            return;
        }
        PostMessage(new
        {
            type = "state",
            payload = _stateSnapshotProvider()
        });
    }

    public void PushStatus(object statusPayload)
    {
        if (!_isReady || !Visible || IsDisposed)
        {
            return;
        }
        PostMessage(new
        {
            type = "statusUpdate",
            payload = statusPayload
        });
    }

    private void ApplyDarkTitleBar()
    {
        try
        {
            int dark = 1;
            Win32.DwmSetWindowAttribute(Handle, Win32.DWMWA_USE_IMMERSIVE_DARK_MODE, ref dark, sizeof(int));
        }
        catch
        {
            // Ignore on older Windows 10 builds where dark titlebar attribute is unsupported.
        }
    }

    private async Task InitializeWebViewAsync()
    {
        try
        {
            var env = await WebViewEnvironmentHost.GetEnvironmentAsync();
            await _webView.EnsureCoreWebView2Async(env);
            if (IsDisposed)
            {
                return;
            }

            WebViewEnvironmentHost.ConfigureVirtualHost(_webView.CoreWebView2, allowDevTools: false);
            _webView.CoreWebView2.ProcessFailed += OnCoreProcessFailed;
            _webView.CoreWebView2.WebMessageReceived += OnWebMessageReceived;
            _webView.CoreWebView2.NavigationCompleted += (_, e) =>
            {
                if (e.IsSuccess && !IsDisposed)
                {
                    _isReady = true;
                    PushState();
                }
            };
            _webView.CoreWebView2.Navigate($"https://{WebViewEnvironmentHost.VirtualHostName}/settings/index.html");
        }
        catch
        {
            ShowFallbackMessage();
        }
    }

    private void OnCoreProcessFailed(object? sender, CoreWebView2ProcessFailedEventArgs e)
    {
        if (IsDisposed)
        {
            return;
        }

        if (e.ProcessFailedKind == CoreWebView2ProcessFailedKind.BrowserProcessExited)
        {
            _isReady = false;
            WebViewEnvironmentHost.ResetEnvironment();
            BrowserProcessExited?.Invoke();
            return;
        }

        if (e.ProcessFailedKind is CoreWebView2ProcessFailedKind.RenderProcessExited
            or CoreWebView2ProcessFailedKind.RenderProcessUnresponsive)
        {
            _isReady = false;
            try
            {
                _webView.Reload();
            }
            catch
            {
                ShowFallbackMessage();
            }
        }
    }

    private void ShowFallbackMessage()
    {
        if (IsDisposed)
        {
            return;
        }

        _webView.Visible = false;
        var label = new Label
        {
            Dock = DockStyle.Fill,
            Text = "Microsoft Edge WebView2 Runtime is required to display CalmSaver settings.\nCalmSaver continues running in the system tray.",
            ForeColor = Color.FromArgb(220, 222, 226),
            BackColor = Color.FromArgb(14, 15, 16),
            TextAlign = ContentAlignment.MiddleCenter,
            Font = new Font("Segoe UI", 10.5f, FontStyle.Regular)
        };
        Controls.Add(label);
    }

    private void OnWebMessageReceived(object? sender, CoreWebView2WebMessageReceivedEventArgs e)
    {
        try
        {
            using var doc = JsonDocument.Parse(e.WebMessageAsJson);
            var root = doc.RootElement;
            string? type = root.TryGetProperty("type", out var t) ? t.GetString() : null;
            if (string.IsNullOrEmpty(type))
            {
                return;
            }

            switch (type)
            {
                case "ready":
                    PushState();
                    break;

                case "updateMonitorConfig":
                    {
                        string? key = TryGetMonitorKey(root);
                        if (!string.IsNullOrEmpty(key) && root.TryGetProperty("monitorConfig", out var cfgEl))
                        {
                            var cfg = JsonSerializer.Deserialize<MonitorConfig>(cfgEl.GetRawText(), JsonOpts);
                            if (cfg is not null)
                            {
                                MonitorConfigUpdated?.Invoke(key, ConfigService.NormalizeMonitorConfig(cfg));
                            }
                        }
                    }
                    break;

                case "applyTimeoutToAll":
                    if (root.TryGetProperty("timeoutSeconds", out var toEl) && toEl.TryGetInt32(out int timeout))
                    {
                        bool useSec = root.TryGetProperty("useSecondsUnit", out var unitEl) && unitEl.GetBoolean();
                        ApplyTimeoutToAllRequested?.Invoke(Math.Clamp(timeout, 5, 14400), useSec);
                    }
                    break;

                case "applyStyleToAll":
                    if (root.TryGetProperty("monitorConfig", out var styleEl))
                    {
                        var cfg = JsonSerializer.Deserialize<MonitorConfig>(styleEl.GetRawText(), JsonOpts);
                        if (cfg is not null)
                        {
                            ApplyStyleToAllRequested?.Invoke(ConfigService.NormalizeMonitorConfig(cfg));
                        }
                    }
                    break;

                case "updateGuards":
                    if (root.TryGetProperty("guards", out var gEl))
                    {
                        var guards = JsonSerializer.Deserialize<GuardConfig>(gEl.GetRawText(), JsonOpts);
                        if (guards is not null)
                        {
                            GuardsUpdated?.Invoke(guards);
                        }
                    }
                    break;

                case "updateGeneral":
                    {
                        bool startWin = root.TryGetProperty("startWithWindows", out var sw) && sw.GetBoolean();
                        bool startMin = root.TryGetProperty("startMinimizedToTray", out var sm) && sm.GetBoolean();
                        bool hotkey = root.TryGetProperty("hotkeyEnabled", out var hk) && hk.GetBoolean();
                        int fadeIn = root.TryGetProperty("fadeInMs", out var fi) && fi.TryGetInt32(out int fiV) ? fiV : 600;
                        int fadeOut = root.TryGetProperty("fadeOutMs", out var fo) && fo.TryGetInt32(out int foV) ? foV : 180;
                        int targetFps = root.TryGetProperty("targetFps", out var fps) && fps.TryGetInt32(out int fpsV) ? fpsV : 30;
                        double renderScale = root.TryGetProperty("renderScale", out var rs) && rs.TryGetDouble(out double rsV) ? rsV : 0.0;
                        GeneralUpdated?.Invoke(startWin, startMin, hotkey, fadeIn, fadeOut, targetFps, renderScale);
                    }
                    break;

                case "previewDisplay":
                    {
                        string? key = TryGetMonitorKey(root);
                        if (!string.IsNullOrEmpty(key))
                        {
                            PreviewDisplayRequested?.Invoke(key);
                        }
                    }
                    break;

                case "sleepIdleNow":
                    SleepIdleRequested?.Invoke();
                    break;

                case "identifyDisplays":
                    IdentifyRequested?.Invoke();
                    break;

                case "refreshDisplays":
                    RefreshDisplaysRequested?.Invoke();
                    break;

                case "togglePause":
                    TogglePauseRequested?.Invoke();
                    break;

                case "openLink":
                    if (root.TryGetProperty("link", out var linkEl) && Links.TryGetValue(linkEl.GetString() ?? "", out var url))
                    {
                        using var browser = Process.Start(new ProcessStartInfo(url) { UseShellExecute = true });
                    }
                    break;

                case "checkForUpdates":
                    _ = CheckForUpdatesAsync();
                    break;
            }
        }
        catch
        {
            // Ignore malformed messages cleanly.
        }
    }

    private async Task CheckForUpdatesAsync()
    {
        var result = await UpdateService.CheckAsync();
        PostMessage(new
        {
            type = "updateResult",
            status = result.Status switch
            {
                UpdateStatus.Available => "available",
                UpdateStatus.UpToDate => "current",
                _ => "failed"
            },
            version = result.Version
        });
    }

    private static string? TryGetMonitorKey(JsonElement root)
    {
        if (root.TryGetProperty("monitorKey", out var mk))
        {
            string? val = mk.GetString();
            if (!string.IsNullOrWhiteSpace(val)) return val;
        }
        if (root.TryGetProperty("deviceName", out var dn))
        {
            string? val = dn.GetString();
            if (!string.IsNullOrWhiteSpace(val)) return val;
        }
        return null;
    }

    private void PostMessage(object payload)
    {
        if (!_isReady || IsDisposed)
        {
            return;
        }
        try
        {
            _webView.CoreWebView2.PostWebMessageAsJson(JsonSerializer.Serialize(payload, JsonOpts));
        }
        catch
        {
            _isReady = false;
        }
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing)
        {
            _webView.Dispose();
        }
        base.Dispose(disposing);
    }
}
