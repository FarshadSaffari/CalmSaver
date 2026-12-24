using System.Text.Json;
using CalmSaver.Models;
using CalmSaver.Native;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

namespace CalmSaver.UI;

internal sealed class SaverOverlayForm : Form
{
    private static readonly JsonSerializerOptions JsonOpts = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase
    };

    private readonly WebView2 _webView;
    private readonly System.Windows.Forms.Timer _hideTimer;
    private bool _isReady;
    private string? _pendingShowMessageJson;
    private string? _pendingConfigJson;
    private bool _shouldBeVisible;

    private MonitorConfig? _lastConfig;
    private int _lastTargetFps = 30;
    private double _lastRenderScale;
    private double _lastSceneDefaultScale = 1.0;

    public string MonitorKey { get; }
    public IntPtr OverlayHandle => IsHandleCreated ? Handle : IntPtr.Zero;

    public event EventHandler? DismissRequested;
    public event EventHandler? BrowserProcessExited;

    public SaverOverlayForm(string monitorKey)
    {
        MonitorKey = monitorKey;

        FormBorderStyle = FormBorderStyle.None;
        ShowInTaskbar = false;
        StartPosition = FormStartPosition.Manual;
        BackColor = Color.Black;
        TopMost = true;

        _webView = new WebView2
        {
            Dock = DockStyle.Fill,
            DefaultBackgroundColor = Color.Black
        };
        Controls.Add(_webView);

        _hideTimer = new System.Windows.Forms.Timer();
        _hideTimer.Tick += (_, _) =>
        {
            _hideTimer.Stop();
            if (!_shouldBeVisible)
            {
                PostToWeb(new { type = "pause" });
                Hide();
            }
        };

        _ = InitializeWebViewAsync();
    }

    protected override bool ShowWithoutActivation => true;

    protected override CreateParams CreateParams
    {
        get
        {
            CreateParams cp = base.CreateParams;
            cp.ExStyle |= Win32.WS_EX_TOOLWINDOW | Win32.WS_EX_TOPMOST | Win32.WS_EX_NOACTIVATE;
            return cp;
        }
    }

    protected override void WndProc(ref Message m)
    {
        if (m.Msg == Win32.WM_MOUSEACTIVATE)
        {
            m.Result = (IntPtr)Win32.MA_NOACTIVATE;
            return;
        }
        base.WndProc(ref m);
    }

    public void ShowOverlay(DisplayInfo display, MonitorConfig config, int fadeInMs, int targetFps, double renderScale, double sceneDefaultScale)
    {
        _shouldBeVisible = true;
        _hideTimer.Stop();
        _lastConfig = config.DeepClone();
        _lastTargetFps = targetFps;
        _lastRenderScale = renderScale;
        _lastSceneDefaultScale = sceneDefaultScale;

        Bounds = new Rectangle(display.X, display.Y, display.Width, display.Height);
        if (!Visible)
        {
            Show();
        }

        Win32.SetWindowPos(
            Handle,
            Win32.HWND_TOPMOST,
            display.X,
            display.Y,
            display.Width,
            display.Height,
            Win32.SWP_NOACTIVATE | Win32.SWP_SHOWWINDOW | Win32.SWP_NOOWNERZORDER);

        string json = BuildShowPayload(_lastConfig, fadeInMs, targetFps, renderScale, sceneDefaultScale);
        if (_isReady)
        {
            TryPostRawJson(json);
        }
        else
        {
            _pendingShowMessageJson = json;
            _pendingConfigJson = null;
        }
    }

    public void UpdateOverlayConfig(MonitorConfig config, int targetFps, double renderScale, double sceneDefaultScale)
    {
        _lastConfig = config.DeepClone();
        _lastTargetFps = targetFps;
        _lastRenderScale = renderScale;
        _lastSceneDefaultScale = sceneDefaultScale;

        if (!_shouldBeVisible)
        {
            return;
        }

        if (!_isReady)
        {
            // Keep pending initial show up to date if settings change before navigation completes.
            _pendingShowMessageJson = BuildShowPayload(_lastConfig, 0, targetFps, renderScale, sceneDefaultScale);
            _pendingConfigJson = null;
            return;
        }

        string json = JsonSerializer.Serialize(new
        {
            type = "updateConfig",
            sceneId = _lastConfig.SceneId,
            sceneParams = _lastConfig.GetOrCreateParamsForScene(_lastConfig.SceneId),
            overlay = _lastConfig.Overlay,
            targetFps,
            renderScale,
            sceneDefaultScale
        }, JsonOpts);

        TryPostRawJson(json);
    }

    public void FadeOutAndHide(int fadeOutMs)
    {
        _shouldBeVisible = false;
        _pendingShowMessageJson = null;
        _pendingConfigJson = null;

        if (!Visible)
        {
            return;
        }

        PostToWeb(new { type = "fadeOut", durationMs = Math.Max(50, fadeOutMs) });
        _hideTimer.Stop();
        _hideTimer.Interval = Math.Max(60, fadeOutMs + 40);
        _hideTimer.Start();
    }

    public void HideImmediately()
    {
        _shouldBeVisible = false;
        _pendingShowMessageJson = null;
        _pendingConfigJson = null;
        _hideTimer.Stop();
        if (Visible)
        {
            PostToWeb(new { type = "pause" });
            Hide();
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
            _webView.CoreWebView2.NavigationCompleted += (_, e) =>
            {
                if (!e.IsSuccess || IsDisposed)
                {
                    return;
                }

                _isReady = true;
                if (_pendingShowMessageJson is not null)
                {
                    TryPostRawJson(_pendingShowMessageJson);
                    _pendingShowMessageJson = null;
                    _pendingConfigJson = null;
                }
                else if (_pendingConfigJson is not null)
                {
                    TryPostRawJson(_pendingConfigJson);
                    _pendingConfigJson = null;
                }
                else if (_shouldBeVisible && _lastConfig is not null)
                {
                    TryPostRawJson(BuildShowPayload(_lastConfig, 0, _lastTargetFps, _lastRenderScale, _lastSceneDefaultScale));
                }
                else if (!_shouldBeVisible)
                {
                    PostToWeb(new { type = "pause" });
                }
            };

            _webView.CoreWebView2.WebMessageReceived += (_, e) =>
            {
                try
                {
                    using var doc = JsonDocument.Parse(e.WebMessageAsJson);
                    if (doc.RootElement.TryGetProperty("type", out var t) && t.GetString() == "dismiss")
                    {
                        DismissRequested?.Invoke(this, EventArgs.Empty);
                    }
                }
                catch
                {
                    // Ignore malformed messages.
                }
            };

            _webView.CoreWebView2.Navigate($"https://{WebViewEnvironmentHost.VirtualHostName}/saver/index.html");
        }
        catch
        {
            // Keep form black without crashing if WebView2 fails to initialize.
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
            BrowserProcessExited?.Invoke(this, EventArgs.Empty);
            return;
        }

        if (e.ProcessFailedKind is CoreWebView2ProcessFailedKind.RenderProcessExited
            or CoreWebView2ProcessFailedKind.RenderProcessUnresponsive)
        {
            _isReady = false;
            if (_shouldBeVisible && _lastConfig is not null)
            {
                _pendingShowMessageJson = BuildShowPayload(_lastConfig, 0, _lastTargetFps, _lastRenderScale, _lastSceneDefaultScale);
                _pendingConfigJson = null;
            }
            try
            {
                _webView.Reload();
            }
            catch
            {
                // Ignore reload failures; overlay remains black fallback.
            }
        }
        // For GpuProcessExited and utility process exits, keep the page alive so WebGL context-restored recovers cleanly.
    }

    private static string BuildShowPayload(MonitorConfig config, int fadeInMs, int targetFps, double renderScale, double sceneDefaultScale)
    {
        return JsonSerializer.Serialize(new
        {
            type = "show",
            fadeInMs,
            sceneId = config.SceneId,
            sceneParams = config.GetOrCreateParamsForScene(config.SceneId),
            overlay = config.Overlay,
            targetFps,
            renderScale,
            sceneDefaultScale
        }, JsonOpts);
    }

    private void PostToWeb(object payload)
    {
        if (!_isReady || IsDisposed)
        {
            return;
        }
        TryPostRawJson(JsonSerializer.Serialize(payload, JsonOpts));
    }

    private void TryPostRawJson(string json)
    {
        if (!_isReady || IsDisposed)
        {
            return;
        }

        try
        {
            _webView.CoreWebView2.PostWebMessageAsJson(json);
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
            _hideTimer.Dispose();
            _webView.Dispose();
        }
        base.Dispose(disposing);
    }
}
