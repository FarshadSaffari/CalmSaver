using System.Drawing.Drawing2D;
using CalmSaver.Models;
using CalmSaver.Native;
using CalmSaver.Services;
using Microsoft.Win32;

namespace CalmSaver.UI;

internal sealed class TrayApplicationContext : ApplicationContext
{
    private const int FocusSettleMs = 1000;

    private readonly ConfigService _configService;
    private readonly SceneCatalogService _sceneCatalog;
    private readonly IReadOnlyList<SceneManifest> _scenes;
    private readonly DisplayService _displayService;
    private readonly IdleTracker _idleTracker;
    private readonly ActivityGuardService _guardService;
    private readonly HotkeyService _hotkeyService;
    private readonly Control _uiMarshaler;

    private readonly Icon _trayIcon;
    private readonly NotifyIcon _notifyIcon;
    private readonly ToolStripMenuItem _pauseMenuItem;
    private readonly ToolStripMenuItem _startupMenuItem;
    private readonly ToolStripMenuItem _sleepIdleMenuItem;

    // The settings window and the overlays exist only while they are on screen. Each one needs a browser,
    // and the browser is nearly all of the memory CalmSaver uses.
    private SettingsForm? _settingsForm;
    private Rectangle _settingsBounds;
    private long _ignoreFocusUntilMs;
    private readonly Dictionary<string, SaverOverlayForm> _overlays = new(StringComparer.OrdinalIgnoreCase);
    private readonly System.Windows.Forms.Timer _tickTimer;
    private readonly EventWaitHandle _showSettingsEvent;
    private readonly RegisteredWaitHandle _showSettingsWaitHandle;

    private AppConfig _config;
    private IReadOnlyList<DisplayInfo> _displays;
    private IReadOnlyList<DisplaySnapshot> _lastSnapshots = Array.Empty<DisplaySnapshot>();
    private long _lastUiPushMs;
    private bool _hasPushedUi;
    private bool _sessionLocked;

    public TrayApplicationContext(bool startMinimizedArg, EventWaitHandle showSettingsEvent)
    {
        _showSettingsEvent = showSettingsEvent;
        _uiMarshaler = new Control();
        _uiMarshaler.CreateControl();

        _configService = new ConfigService();
        bool isFirstRun = !_configService.ConfigExists;
        _config = _configService.Load();
        StartupService.RefreshPathIfEnabled();
        _config.StartWithWindows = StartupService.IsEnabled();

        _sceneCatalog = new SceneCatalogService();
        _scenes = _sceneCatalog.LoadScenes();
        _displayService = new DisplayService();
        _idleTracker = new IdleTracker();
        _guardService = new ActivityGuardService();
        _hotkeyService = new HotkeyService();

        _displays = _displayService.GetDisplays();
        EnsureMonitorConfigsExist();

        _trayIcon = CreateTopographicIcon();

        _pauseMenuItem = new ToolStripMenuItem("Pause all screensavers")
        {
            Checked = _config.GlobalPaused
        };
        _pauseMenuItem.Click += (_, _) => TogglePause();

        _startupMenuItem = new ToolStripMenuItem("Start with Windows")
        {
            Checked = _config.StartWithWindows
        };
        _startupMenuItem.Click += (_, _) => ToggleStartup();

        var openItem = new ToolStripMenuItem("Open CalmSaver settings")
        {
            Font = new Font("Segoe UI", 9f, FontStyle.Bold)
        };
        openItem.Click += (_, _) => OpenSettings();

        _sleepIdleMenuItem = new ToolStripMenuItem($"Sleep inactive displays now ({HotkeyService.ShortcutLabel})");
        _sleepIdleMenuItem.Click += (_, _) => SleepIdleOrWake();

        var identifyItem = new ToolStripMenuItem("Identify displays");
        identifyItem.Click += (_, _) => IdentifyDisplays();

        var quitItem = new ToolStripMenuItem("Quit CalmSaver");
        quitItem.Click += (_, _) => ExitThread();

        var menu = new ContextMenuStrip();
        menu.Items.Add(openItem);
        menu.Items.Add(_sleepIdleMenuItem);
        menu.Items.Add(_pauseMenuItem);
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add(identifyItem);
        menu.Items.Add(_startupMenuItem);
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add(quitItem);

        _notifyIcon = new NotifyIcon
        {
            Icon = _trayIcon,
            Text = "CalmSaver (System Tray)",
            Visible = true,
            ContextMenuStrip = menu
        };
        _notifyIcon.DoubleClick += (_, _) => OpenSettings();

        _hotkeyService.HotkeyPressed += (_, _) => SleepIdleOrWake();
        _hotkeyService.SetEnabled(_config.HotkeyEnabled);
        UpdateSleepMenuText();

        SystemEvents.DisplaySettingsChanged += OnDisplaySettingsChanged;
        SystemEvents.SessionSwitch += OnSessionSwitch;

        _tickTimer = new System.Windows.Forms.Timer { Interval = 150 };
        _tickTimer.Tick += OnTick;
        _tickTimer.Start();

        _showSettingsWaitHandle = ThreadPool.RegisterWaitForSingleObject(
            _showSettingsEvent,
            (_, _) =>
            {
                try
                {
                    if (!_uiMarshaler.IsDisposed && _uiMarshaler.IsHandleCreated)
                    {
                        _uiMarshaler.BeginInvoke(OpenSettings);
                    }
                }
                catch
                {
                    // Ignore shutdown race.
                }
            },
            null,
            -1,
            executeOnlyOnce: false);

        if (isFirstRun || (!startMinimizedArg && !_config.StartMinimizedToTray))
        {
            OpenSettings();
        }
    }

    private SettingsForm CreateSettingsForm()
    {
        var form = new SettingsForm(_trayIcon, BuildStateSnapshot);
        if (Screen.AllScreens.Any(s => s.WorkingArea.IntersectsWith(_settingsBounds)))
        {
            form.StartPosition = FormStartPosition.Manual;
            form.Bounds = _settingsBounds;
        }

        form.FormClosed += (_, _) =>
        {
            _settingsBounds = form.WindowState == FormWindowState.Normal ? form.Bounds : form.RestoreBounds;
            _settingsForm = null;
            _ignoreFocusUntilMs = Environment.TickCount64 + FocusSettleMs;
            ReleaseBrowserIfUnused();
        };

        form.MonitorConfigUpdated += (monitorKey, updated) =>
        {
            _config.Monitors[monitorKey] = ConfigService.NormalizeMonitorConfig(updated);
            _configService.Save(_config);
            if (_overlays.TryGetValue(monitorKey, out var overlay) && _idleTracker.IsSleeping(monitorKey))
            {
                var monCfg = _config.Monitors[monitorKey];
                overlay.UpdateOverlayConfig(monCfg, _config.TargetFps, _config.RenderScale, GetSceneDefaultScale(monCfg.SceneId));
            }
            form.PushStatus(BuildStatusPayload());
        };

        form.ApplyTimeoutToAllRequested += (timeoutSec, useSecUnit) =>
        {
            foreach (var d in _displays)
            {
                var m = ConfigService.GetOrCreateMonitorConfig(_config, d.MonitorKey);
                m.TimeoutSeconds = Math.Clamp(timeoutSec, 5, 14400);
                m.UseSecondsUnit = useSecUnit;
            }
            _configService.Save(_config);
            form.PushState();
        };

        form.ApplyStyleToAllRequested += source =>
        {
            var normalizedSource = ConfigService.NormalizeMonitorConfig(source);
            foreach (var d in _displays)
            {
                var m = ConfigService.GetOrCreateMonitorConfig(_config, d.MonitorKey);
                m.SceneId = normalizedSource.SceneId;
                m.Overlay = new OverlayConfig
                {
                    Mode = normalizedSource.Overlay.Mode,
                    Position = normalizedSource.Overlay.Position,
                    Use24Hour = normalizedSource.Overlay.Use24Hour,
                    ShowSeconds = normalizedSource.Overlay.ShowSeconds,
                    PixelDrift = normalizedSource.Overlay.PixelDrift
                };
                foreach (var kvp in normalizedSource.SceneParams)
                {
                    m.SceneParams[kvp.Key] = new Dictionary<string, double>(kvp.Value, StringComparer.OrdinalIgnoreCase);
                }

                if (_overlays.TryGetValue(d.MonitorKey, out var overlay) && _idleTracker.IsSleeping(d.MonitorKey))
                {
                    overlay.UpdateOverlayConfig(m, _config.TargetFps, _config.RenderScale, GetSceneDefaultScale(m.SceneId));
                }
            }
            _configService.Save(_config);
            form.PushState();
        };

        form.GuardsUpdated += guards =>
        {
            _config.Guards = guards;
            _guardService.InvalidateCache();
            _configService.Save(_config);
            form.PushStatus(BuildStatusPayload());
        };

        form.GeneralUpdated += (startWin, startMin, hotkey, fadeIn, fadeOut, targetFps, renderScale) =>
        {
            _config.StartWithWindows = startWin;
            _config.StartMinimizedToTray = startMin;
            _config.HotkeyEnabled = hotkey;
            _config.FadeInMs = Math.Clamp(fadeIn, 100, 3000);
            _config.FadeOutMs = Math.Clamp(fadeOut, 50, 1500);
            _config.TargetFps = targetFps is 0 or 30 or 60 ? targetFps : 30;
            _config.RenderScale = !double.IsFinite(renderScale) || renderScale <= 0.0
                ? 0.0
                : Math.Clamp(renderScale, 0.5, 1.0);

            StartupService.SetEnabled(startWin);
            _startupMenuItem.Checked = StartupService.IsEnabled();
            _hotkeyService.SetEnabled(hotkey);
            UpdateSleepMenuText();
            _configService.Save(_config);

            foreach (var d in _displays)
            {
                if (_overlays.TryGetValue(d.MonitorKey, out var overlay) && _idleTracker.IsSleeping(d.MonitorKey))
                {
                    var m = ConfigService.GetOrCreateMonitorConfig(_config, d.MonitorKey);
                    overlay.UpdateOverlayConfig(m, _config.TargetFps, _config.RenderScale, GetSceneDefaultScale(m.SceneId));
                }
            }

            form.PushStatus(BuildStatusPayload());
        };

        form.PreviewDisplayRequested += monitorKey =>
        {
            _idleTracker.ForcePreview(monitorKey, Environment.TickCount64);
            ProcessIdleTick(Environment.TickCount64, forceUiPush: true);
        };

        form.SleepIdleRequested += SleepIdleOrWake;
        form.IdentifyRequested += IdentifyDisplays;
        form.RefreshDisplaysRequested += () =>
        {
            _displays = _displayService.GetDisplays();
            EnsureMonitorConfigsExist();
            _guardService.InvalidateCache();
            ProcessIdleTick(Environment.TickCount64, forceUiPush: true);
            form.PushState();
        };
        form.TogglePauseRequested += TogglePause;
        form.BrowserProcessExited += () =>
        {
            form.Dispose();
            _settingsForm = CreateSettingsForm();
            _settingsForm.BringToFrontAndFocus();
        };

        return form;
    }

    private void OnTick(object? sender, EventArgs e)
    {
        ProcessIdleTick(Environment.TickCount64, forceUiPush: false);
    }

    private void ProcessIdleTick(long nowMs, bool forceUiPush)
    {
        if (_sessionLocked)
        {
            return;
        }

        if (!Win32.GetCursorPos(out var pt))
        {
            pt = new Win32.POINT();
        }

        var lii = new Win32.LASTINPUTINFO { cbSize = (uint)System.Runtime.InteropServices.Marshal.SizeOf<Win32.LASTINPUTINFO>() };
        Win32.GetLastInputInfo(ref lii);

        string? cursorMonitorKey = DisplayService.GetMonitorKeyForPoint(pt.X, pt.Y, _displays);
        // Closing settings moves the focus, maybe to a window behind a screensaver, and an overlay can hold it too.
        // Nobody chose that display, so the click or key that did it counts for the display with the cursor.
        IntPtr foreground = Win32.GetForegroundWindow();
        bool focusWasChosen = nowMs >= _ignoreFocusUntilMs && !_overlays.Values.Any(o => o.OverlayHandle == foreground);
        string? focusedMonitorKey = focusWasChosen ? DisplayService.GetMonitorKeyForForegroundWindow(_displays) : null;

        var sleepingSet = _idleTracker.GetSleepingMonitors();
        var ownHandles = new HashSet<IntPtr>();
        foreach (var overlay in _overlays.Values)
        {
            if (overlay.OverlayHandle != IntPtr.Zero)
            {
                ownHandles.Add(overlay.OverlayHandle);
            }
        }
        if (_settingsForm is { IsHandleCreated: true })
        {
            ownHandles.Add(_settingsForm.Handle);
        }

        var guards = _guardService.EvaluateGuards(_displays, _config.Guards, sleepingSet, ownHandles);

        var tick = _idleTracker.Update(new IdleTickInput(
            nowMs,
            _displays,
            _config,
            pt.X,
            pt.Y,
            cursorMonitorKey,
            focusedMonitorKey,
            lii.dwTime,
            guards));

        foreach (var display in tick.DisplaysToSleep)
        {
            var overlay = GetOrCreateOverlay(display.MonitorKey);
            var mCfg = ConfigService.GetOrCreateMonitorConfig(_config, display.MonitorKey);
            overlay.ShowOverlay(display, mCfg, _config.FadeInMs, _config.TargetFps, _config.RenderScale, GetSceneDefaultScale(mCfg.SceneId));
        }

        foreach (var display in tick.DisplaysToWake)
        {
            if (_overlays.TryGetValue(display.MonitorKey, out var overlay))
            {
                overlay.FadeOutAndHide(_config.FadeOutMs);
            }
        }

        _lastSnapshots = tick.Snapshots;

        if (_settingsForm is { Visible: true } && (forceUiPush || !_hasPushedUi || (nowMs - _lastUiPushMs) >= 900))
        {
            _hasPushedUi = true;
            _lastUiPushMs = nowMs;
            _settingsForm.PushStatus(BuildStatusPayload());
        }
    }

    private SaverOverlayForm GetOrCreateOverlay(string monitorKey)
    {
        if (!_overlays.TryGetValue(monitorKey, out var form) || form.IsDisposed)
        {
            form = new SaverOverlayForm(monitorKey);
            form.DismissRequested += (_, _) =>
            {
                _idleTracker.WakeMonitor(monitorKey, Environment.TickCount64);
                ProcessIdleTick(Environment.TickCount64, forceUiPush: true);
            };
            form.FadedOut += (_, _) => CloseOverlay(monitorKey);
            form.BrowserProcessExited += (_, _) =>
            {
                if (_overlays.TryGetValue(monitorKey, out var dead) && ReferenceEquals(dead, form))
                {
                    if (!dead.IsDisposed)
                    {
                        dead.Dispose();
                    }
                    _overlays.Remove(monitorKey);
                }

                if (!_sessionLocked && _idleTracker.IsSleeping(monitorKey))
                {
                    var display = _displays.FirstOrDefault(d => string.Equals(d.MonitorKey, monitorKey, StringComparison.OrdinalIgnoreCase));
                    if (display is not null)
                    {
                        var rebuilt = GetOrCreateOverlay(monitorKey);
                        var mCfg = ConfigService.GetOrCreateMonitorConfig(_config, monitorKey);
                        rebuilt.ShowOverlay(display, mCfg, 0, _config.TargetFps, _config.RenderScale, GetSceneDefaultScale(mCfg.SceneId));
                    }
                }
            };
            _overlays[monitorKey] = form;
        }
        return form;
    }

    private void CloseOverlay(string monitorKey)
    {
        if (_overlays.Remove(monitorKey, out var overlay))
        {
            overlay.Dispose();
        }
        ReleaseBrowserIfUnused();
    }

    private void ReleaseBrowserIfUnused()
    {
        if (_overlays.Count == 0 && _settingsForm is null)
        {
            // The browser exits with its last window, so the next window needs a new environment.
            WebViewEnvironmentHost.ResetEnvironment();
        }
    }

    private void SleepIdleOrWake()
    {
        if (_sessionLocked)
        {
            return;
        }

        long nowMs = Environment.TickCount64;
        if (_idleTracker.HasAnySleeping)
        {
            _idleTracker.WakeAll(nowMs);
        }
        else
        {
            Win32.GetCursorPos(out var pt);
            string? activeKey = DisplayService.GetMonitorKeyForPoint(pt.X, pt.Y, _displays)
                ?? DisplayService.GetMonitorKeyForForegroundWindow(_displays);
            _idleTracker.ForceSleepIdle(_displays, _config, activeKey, nowMs);
        }
        ProcessIdleTick(nowMs, forceUiPush: true);
    }

    private void TogglePause()
    {
        _config.GlobalPaused = !_config.GlobalPaused;
        _pauseMenuItem.Checked = _config.GlobalPaused;
        _configService.Save(_config);
        ProcessIdleTick(Environment.TickCount64, forceUiPush: true);
    }

    private void ToggleStartup()
    {
        bool next = !_config.StartWithWindows;
        _config.StartWithWindows = next;
        StartupService.SetEnabled(next);
        _startupMenuItem.Checked = StartupService.IsEnabled();
        _configService.Save(_config);
        _settingsForm?.PushState();
    }

    private void OpenSettings()
    {
        _displays = _displayService.GetDisplays();
        EnsureMonitorConfigsExist();
        _settingsForm ??= CreateSettingsForm();
        _settingsForm.BringToFrontAndFocus();
    }

    private void IdentifyDisplays()
    {
        foreach (var d in _displays)
        {
            var banner = new IdentifyBannerForm(d);
            banner.ShowCentered();
        }
    }

    private void OnSessionSwitch(object? sender, SessionSwitchEventArgs e)
    {
        try
        {
            if (_uiMarshaler.IsDisposed || !_uiMarshaler.IsHandleCreated) return;
            _uiMarshaler.BeginInvoke(() =>
            {
                if (e.Reason == SessionSwitchReason.SessionLock)
                {
                    _sessionLocked = true;
                    _idleTracker.WakeAll(Environment.TickCount64);
                    foreach (string key in _overlays.Keys.ToList())
                    {
                        CloseOverlay(key);
                    }
                }
                else if (e.Reason == SessionSwitchReason.SessionUnlock)
                {
                    _sessionLocked = false;
                    _idleTracker.WakeAll(Environment.TickCount64);
                    ProcessIdleTick(Environment.TickCount64, forceUiPush: true);
                }
            });
        }
        catch
        {
            // Ignore shutdown races.
        }
    }

    private void OnDisplaySettingsChanged(object? sender, EventArgs e)
    {
        try
        {
            if (_uiMarshaler.IsDisposed || !_uiMarshaler.IsHandleCreated) return;
            _uiMarshaler.BeginInvoke(() =>
            {
                _displays = _displayService.GetDisplays();
                EnsureMonitorConfigsExist();
                _guardService.InvalidateCache();

                var activeKeys = new HashSet<string>(_displays.Select(d => d.MonitorKey), StringComparer.OrdinalIgnoreCase);
                foreach (var stale in _overlays.Keys.Where(k => !activeKeys.Contains(k)).ToList())
                {
                    CloseOverlay(stale);
                }

                // Reposition currently sleeping overlays to match updated resolution/arrangement.
                foreach (var display in _displays)
                {
                    if (_idleTracker.IsSleeping(display.MonitorKey) &&
                        _overlays.TryGetValue(display.MonitorKey, out var overlay) &&
                        !overlay.IsDisposed)
                    {
                        var mCfg = ConfigService.GetOrCreateMonitorConfig(_config, display.MonitorKey);
                        overlay.ShowOverlay(display, mCfg, 0, _config.TargetFps, _config.RenderScale, GetSceneDefaultScale(mCfg.SceneId));
                    }
                }

                ProcessIdleTick(Environment.TickCount64, forceUiPush: true);
                _settingsForm?.PushState();
            });
        }
        catch
        {
            // Ignore shutdown races.
        }
    }

    private void EnsureMonitorConfigsExist()
    {
        bool changed = false;
        foreach (var d in _displays)
        {
            if (!_config.Monitors.ContainsKey(d.MonitorKey))
            {
                // Migrate legacy GDI-keyed entry (e.g. \\.\DISPLAY1) if present.
                if (!string.Equals(d.MonitorKey, d.DeviceName, StringComparison.OrdinalIgnoreCase) &&
                    _config.Monitors.TryGetValue(d.DeviceName, out var legacyCfg))
                {
                    _config.Monitors[d.MonitorKey] = legacyCfg;
                    _config.Monitors.Remove(d.DeviceName);
                }
                else
                {
                    _config.Monitors[d.MonitorKey] = new MonitorConfig();
                }
                changed = true;
            }
        }
        if (changed)
        {
            _configService.Save(_config);
        }
    }

    private void UpdateSleepMenuText()
    {
        if (_config.HotkeyEnabled && _hotkeyService.IsRegistered)
        {
            _sleepIdleMenuItem.Text = $"Sleep inactive displays now ({HotkeyService.ShortcutLabel})";
        }
        else if (_config.HotkeyEnabled)
        {
            _sleepIdleMenuItem.Text = "Sleep inactive displays now (shortcut unavailable)";
        }
        else
        {
            _sleepIdleMenuItem.Text = "Sleep inactive displays now";
        }
    }

    private object BuildStateSnapshot()
    {
        if (_lastSnapshots.Count == 0)
        {
            _lastSnapshots = _displays.Select(d =>
            {
                var cfg = ConfigService.GetOrCreateMonitorConfig(_config, d.MonitorKey);
                return new DisplaySnapshot(
                    d.DeviceName,
                    d.MonitorKey,
                    d.Index,
                    d.FriendlyName,
                    d.IsPrimary,
                    d.X,
                    d.Y,
                    d.Width,
                    d.Height,
                    d.RefreshHz,
                    cfg.Enabled ? "active" : "disabled",
                    0,
                    cfg.TimeoutSeconds,
                    null);
            }).ToList();
        }

        return new
        {
            displays = _lastSnapshots,
            config = _config,
            scenes = _scenes,
            configPath = _configService.ConfigPath,
            version = UpdateService.CurrentVersion.ToString(),
            hotkeyRegistered = _hotkeyService.IsRegistered,
            hotkeyLabel = HotkeyService.ShortcutLabel
        };
    }

    private double GetSceneDefaultScale(string sceneId)
    {
        for (int i = 0; i < _scenes.Count; i++)
        {
            if (string.Equals(_scenes[i].Id, sceneId, StringComparison.OrdinalIgnoreCase))
            {
                return _scenes[i].DefaultRenderScale > 0 ? _scenes[i].DefaultRenderScale : 1.0;
            }
        }
        return 1.0;
    }

    private object BuildStatusPayload()
    {
        return new
        {
            displays = _lastSnapshots,
            globalPaused = _config.GlobalPaused,
            startWithWindows = _config.StartWithWindows,
            hotkeyRegistered = _hotkeyService.IsRegistered,
            hotkeyLabel = HotkeyService.ShortcutLabel
        };
    }

    private static Icon CreateTopographicIcon()
    {
        using var bmp = new Bitmap(32, 32);
        using var g = Graphics.FromImage(bmp);
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.Clear(Color.Transparent);

        using var bgBrush = new SolidBrush(Color.FromArgb(14, 15, 16));
        using var borderPen = new Pen(Color.FromArgb(72, 75, 82), 1.2f);
        g.FillEllipse(bgBrush, 1, 1, 30, 30);
        g.DrawEllipse(borderPen, 1, 1, 30, 30);

        using var outerPen = new Pen(Color.FromArgb(165, 168, 174), 1.3f);
        using var midPen = new Pen(Color.FromArgb(242, 242, 240), 1.5f);
        using var innerPen = new Pen(Color.FromArgb(242, 242, 240), 1.4f);

        g.DrawEllipse(outerPen, 6, 7, 20, 18);
        g.DrawEllipse(midPen, 9, 10, 14, 12);
        g.DrawEllipse(innerPen, 13, 13, 7, 6);

        IntPtr hIcon = bmp.GetHicon();
        try
        {
            using var raw = Icon.FromHandle(hIcon);
            return (Icon)raw.Clone();
        }
        finally
        {
            Win32.DestroyIcon(hIcon);
        }
    }

    protected override void ExitThreadCore()
    {
        SystemEvents.DisplaySettingsChanged -= OnDisplaySettingsChanged;
        SystemEvents.SessionSwitch -= OnSessionSwitch;
        _tickTimer.Stop();
        _tickTimer.Dispose();
        _showSettingsWaitHandle.Unregister(null);
        _hotkeyService.Dispose();
        _notifyIcon.Visible = false;
        _notifyIcon.Dispose();
        foreach (var overlay in _overlays.Values)
        {
            overlay.Dispose();
        }
        _overlays.Clear();
        _settingsForm?.Dispose();
        _uiMarshaler.Dispose();
        _trayIcon.Dispose();
        base.ExitThreadCore();
    }
}
