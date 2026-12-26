using System.Diagnostics;
using System.Text;
using CalmSaver.Models;
using CalmSaver.Native;
using Microsoft.Win32;
using Windows.Media.Control;

namespace CalmSaver.Services;

public sealed class ActivityGuardService
{
    private const long GuardCacheDurationMs = 2500;

    private static readonly HashSet<string> ShellClasses = new(StringComparer.OrdinalIgnoreCase)
    {
        "Progman",
        "WorkerW",
        "Shell_TrayWnd",
        "Shell_SecondaryTrayWnd",
        "Windows.UI.Core.CoreWindow",
        "EdgeUiInputTopWndClass",
        "DummyDwmListenerWindow"
    };

    private static readonly HashSet<string> CaptureProcesses = new(StringComparer.OrdinalIgnoreCase)
    {
        "obs64",
        "obs32",
        "streamlabs obs",
        "streamlabs desktop",
        "xsplit.core"
    };

    private long _lastEvalMs;
    private string _lastCacheKey = "";
    private Dictionary<string, string?>? _cachedResult;

    private DateTime _lastMediaCheckUtc = DateTime.MinValue;
    private int _mediaCheckInFlight;
    private volatile IReadOnlyList<MediaSession> _playingMedia = [];

    public void InvalidateCache()
    {
        _lastEvalMs = 0;
        _cachedResult = null;
    }

    public Dictionary<string, string?> EvaluateGuards(
        IReadOnlyList<DisplayInfo> displays,
        GuardConfig guards,
        IReadOnlySet<string>? sleepingMonitors = null,
        IReadOnlySet<IntPtr>? excludedHandles = null)
    {
        long nowMs = Environment.TickCount64;
        string cacheKey = BuildCacheKey(displays, guards, sleepingMonitors);

        if (_cachedResult is not null &&
            (nowMs - _lastEvalMs) < GuardCacheDurationMs &&
            string.Equals(cacheKey, _lastCacheKey, StringComparison.Ordinal))
        {
            return _cachedResult;
        }

        var result = EvaluateGuardsCore(displays, guards, sleepingMonitors, excludedHandles);
        _lastEvalMs = nowMs;
        _lastCacheKey = cacheKey;
        _cachedResult = result;
        return result;
    }

    private Dictionary<string, string?> EvaluateGuardsCore(
        IReadOnlyList<DisplayInfo> displays,
        GuardConfig guards,
        IReadOnlySet<string>? sleepingMonitors,
        IReadOnlySet<IntPtr>? excludedHandles)
    {
        var result = new Dictionary<string, string?>(StringComparer.OrdinalIgnoreCase);
        foreach (var d in displays)
        {
            result[d.MonitorKey] = null;
        }

        if (guards.PauseOnMediaPlaying)
        {
            TriggerMediaCheckIfDue();
            var playing = _playingMedia;
            if (playing.Count > 0)
            {
                foreach (var monitorKey in MediaWindowMatcher.FindMonitors(playing, MediaWindowMatcher.SnapshotWindows(displays)))
                {
                    result[monitorKey] = "Media playing";
                }
            }
        }

        if (guards.PauseOnPresentation)
        {
            // Ignore QUNS_BUSY (triggered by any topmost fullscreen overlay)
            // and only check QUNS_RUNNING_D3D_FULL_SCREEN while no CalmSaver overlay is sleeping.
            bool anySleeping = sleepingMonitors is { Count: > 0 };
            if (Win32.SHQueryUserNotificationState(out var quns) == 0 &&
                (quns == Win32.QUERY_USER_NOTIFICATION_STATE.QUNS_PRESENTATION_MODE ||
                 (!anySleeping && quns == Win32.QUERY_USER_NOTIFICATION_STATE.QUNS_RUNNING_D3D_FULL_SCREEN)))
            {
                string label = quns == Win32.QUERY_USER_NOTIFICATION_STATE.QUNS_RUNNING_D3D_FULL_SCREEN
                    ? "Fullscreen 3D app"
                    : "Presentation mode";
                SetAll(result, label);
                return result;
            }
        }

        HashSet<string>? runningProcesses = null;
        if (guards.PauseOnActiveCall || guards.PauseOnScreenShare || guards.PauseOnFullscreenApp)
        {
            runningProcesses = SnapshotRunningProcessNames();
        }

        if (guards.PauseOnActiveCall && runningProcesses is not null && IsMicrophoneOrCameraInUse(runningProcesses))
        {
            SetAll(result, "Active call (mic/camera)");
            return result;
        }

        if (guards.PauseOnScreenShare && runningProcesses is not null && IsScreenCaptureActive(runningProcesses))
        {
            SetAll(result, "Screen capture active");
            return result;
        }

        if (guards.PauseOnFullscreenApp)
        {
            var fullscreenMonitors = FindMonitorsWithFullscreenApp(displays, sleepingMonitors, excludedHandles);
            foreach (var monitorKey in fullscreenMonitors)
            {
                result[monitorKey] = "Fullscreen app";
            }
        }

        return result;
    }

    public static bool IsActiveCapabilitySession(
        long startFileTime,
        long stopFileTime,
        long bootFileTime,
        bool isNonPackaged,
        string subKeyName,
        IReadOnlySet<string> runningProcessNames)
    {
        if (startFileTime <= 0 || stopFileTime != 0)
        {
            return false;
        }

        // Ignore stale Stop==0 entries left behind by crashes or power loss prior to current boot.
        if (startFileTime < bootFileTime)
        {
            return false;
        }

        if (isNonPackaged)
        {
            string normalizedPath = subKeyName.Replace('#', '\\');
            string procName = Path.GetFileNameWithoutExtension(normalizedPath);
            if (string.IsNullOrWhiteSpace(procName) || !runningProcessNames.Contains(procName))
            {
                return false;
            }
        }

        return true;
    }

    private void TriggerMediaCheckIfDue()
    {
        var now = DateTime.UtcNow;
        if ((now - _lastMediaCheckUtc).TotalMilliseconds < 2000)
        {
            return;
        }

        if (Interlocked.CompareExchange(ref _mediaCheckInFlight, 1, 0) != 0)
        {
            return;
        }

        _lastMediaCheckUtc = now;
        _ = Task.Run(async () =>
        {
            try
            {
                var manager = await GlobalSystemMediaTransportControlsSessionManager.RequestAsync();
                var sessions = manager.GetSessions();
                var playing = new List<MediaSession>();
                foreach (var session in sessions)
                {
                    var info = session.GetPlaybackInfo();
                    if (info.PlaybackStatus == GlobalSystemMediaTransportControlsSessionPlaybackStatus.Playing)
                    {
                        playing.Add(new MediaSession(session.SourceAppUserModelId ?? "", await GetMediaTitleAsync(session)));
                    }
                }
                _playingMedia = playing;
            }
            catch
            {
                _playingMedia = [];
            }
            finally
            {
                Interlocked.Exchange(ref _mediaCheckInFlight, 0);
            }
        });
    }

    private static async Task<string> GetMediaTitleAsync(GlobalSystemMediaTransportControlsSession session)
    {
        try
        {
            return (await session.TryGetMediaPropertiesAsync())?.Title ?? "";
        }
        catch
        {
            return ""; // Some players do not share a title. The app itself can still be matched.
        }
    }

    private static HashSet<string> FindMonitorsWithFullscreenApp(
        IReadOnlyList<DisplayInfo> displays,
        IReadOnlySet<string>? sleepingMonitors,
        IReadOnlySet<IntPtr>? excludedHandles)
    {
        var matched = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var candidateDisplays = displays
            .Where(d => sleepingMonitors is null || !sleepingMonitors.Contains(d.MonitorKey))
            .ToList();
        if (candidateDisplays.Count == 0)
        {
            return matched;
        }

        uint ownPid = (uint)Environment.ProcessId;
        var sb = new StringBuilder(128);

        Win32.EnumWindows((hWnd, _) =>
        {
            if (excludedHandles is not null && excludedHandles.Contains(hWnd))
            {
                return true;
            }

            if (!Win32.IsWindowVisible(hWnd) || Win32.IsIconic(hWnd))
            {
                return true;
            }

            // Skip standard maximized desktop windows (have caption and overshoot edges by ~8 px),
            // while still detecting borderless maximized fullscreen windows.
            long style = Win32.GetWindowStyle(hWnd);
            if ((style & Win32.WS_MAXIMIZE) != 0 && (style & Win32.WS_CAPTION) == Win32.WS_CAPTION)
            {
                return true;
            }

            Win32.GetWindowThreadProcessId(hWnd, out uint pid);
            if (pid == ownPid)
            {
                return true;
            }

            IntPtr owner = Win32.GetWindow(hWnd, Win32.GW_OWNER);
            if (owner != IntPtr.Zero)
            {
                if (excludedHandles is not null && excludedHandles.Contains(owner))
                {
                    return true;
                }
                Win32.GetWindowThreadProcessId(owner, out uint ownerPid);
                if (ownerPid == ownPid)
                {
                    return true;
                }
            }

            long exStyle = Win32.GetWindowExStyle(hWnd);
            if ((exStyle & (Win32.WS_EX_TOOLWINDOW | Win32.WS_EX_TRANSPARENT | Win32.WS_EX_NOACTIVATE)) != 0)
            {
                return true;
            }

            if ((exStyle & Win32.WS_EX_LAYERED) != 0 &&
                Win32.GetLayeredWindowAttributes(hWnd, out uint _, out byte alpha, out uint dwFlags) &&
                (dwFlags & Win32.LWA_ALPHA) != 0 &&
                alpha == 0)
            {
                return true;
            }

            if (Win32.DwmGetWindowAttribute(hWnd, Win32.DWMWA_CLOAKED, out int cloaked, sizeof(int)) == 0 && cloaked != 0)
            {
                return true;
            }

            sb.Clear();
            Win32.GetClassName(hWnd, sb, sb.Capacity);
            if (ShellClasses.Contains(sb.ToString()))
            {
                return true;
            }

            if (!Win32.GetWindowRect(hWnd, out var rect) || rect.Width <= 0 || rect.Height <= 0)
            {
                return true;
            }

            foreach (var d in candidateDisplays)
            {
                if (matched.Contains(d.MonitorKey))
                {
                    continue;
                }

                bool coversWidth = rect.Left <= d.X + 4 && rect.Right >= d.X + d.Width - 4;
                bool coversHeight = rect.Top <= d.Y + 4 && rect.Bottom >= d.Y + d.Height - 4;
                if (coversWidth && coversHeight)
                {
                    if (IsWebViewHostProcess(pid))
                    {
                        return true;
                    }
                    matched.Add(d.MonitorKey);
                }
            }

            return matched.Count < candidateDisplays.Count;
        }, IntPtr.Zero);

        return matched;
    }

    private static bool IsWebViewHostProcess(uint pid)
    {
        try
        {
            using var proc = Process.GetProcessById((int)pid);
            return string.Equals(proc.ProcessName, "msedgewebview2", StringComparison.OrdinalIgnoreCase);
        }
        catch
        {
            return false;
        }
    }

    private static bool IsMicrophoneOrCameraInUse(HashSet<string> runningProcesses)
    {
        long bootFileTime = DateTime.UtcNow.AddMilliseconds(-Environment.TickCount64).ToFileTimeUtc();
        return IsCapabilityActive(@"SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\microphone", bootFileTime, runningProcesses)
            || IsCapabilityActive(@"SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\webcam", bootFileTime, runningProcesses);
    }

    private static bool IsCapabilityActive(string subKeyPath, long bootFileTime, HashSet<string> runningProcesses)
    {
        try
        {
            using var root = Registry.CurrentUser.OpenSubKey(subKeyPath);
            if (root is null)
            {
                return false;
            }

            foreach (string name in root.GetSubKeyNames())
            {
                if (string.Equals(name, "NonPackaged", StringComparison.OrdinalIgnoreCase))
                {
                    using var nonPackaged = root.OpenSubKey(name);
                    if (nonPackaged is null) continue;
                    foreach (string appName in nonPackaged.GetSubKeyNames())
                    {
                        using var appKey = nonPackaged.OpenSubKey(appName);
                        if (HasActiveSession(appKey, bootFileTime, isNonPackaged: true, appName, runningProcesses))
                        {
                            return true;
                        }
                    }
                }
                else
                {
                    using var appKey = root.OpenSubKey(name);
                    if (HasActiveSession(appKey, bootFileTime, isNonPackaged: false, name, runningProcesses))
                    {
                        return true;
                    }
                }
            }
        }
        catch
        {
            return false;
        }
        return false;
    }

    private static bool HasActiveSession(
        RegistryKey? key,
        long bootFileTime,
        bool isNonPackaged,
        string subKeyName,
        HashSet<string> runningProcesses)
    {
        if (key is null) return false;
        object? startObj = key.GetValue("LastUsedTimeStart");
        object? stopObj = key.GetValue("LastUsedTimeStop");
        if (startObj is long start && stopObj is long stop)
        {
            return IsActiveCapabilitySession(start, stop, bootFileTime, isNonPackaged, subKeyName, runningProcesses);
        }
        return false;
    }

    private static HashSet<string> SnapshotRunningProcessNames()
    {
        var names = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        try
        {
            foreach (var proc in Process.GetProcesses())
            {
                try
                {
                    names.Add(proc.ProcessName);
                }
                finally
                {
                    proc.Dispose();
                }
            }
        }
        catch
        {
            // Ignore transient process enumeration failures.
        }
        return names;
    }

    private static bool IsScreenCaptureActive(HashSet<string> runningProcesses)
    {
        foreach (string cap in CaptureProcesses)
        {
            if (runningProcesses.Contains(cap))
            {
                return true;
            }
        }
        return false;
    }

    private static string BuildCacheKey(IReadOnlyList<DisplayInfo> displays, GuardConfig g, IReadOnlySet<string>? sleepingMonitors)
    {
        var sb = new StringBuilder();
        sb.Append(g.PauseOnFullscreenApp ? '1' : '0')
          .Append(g.PauseOnMediaPlaying ? '1' : '0')
          .Append(g.PauseOnPresentation ? '1' : '0')
          .Append(g.PauseOnActiveCall ? '1' : '0')
          .Append(g.PauseOnScreenShare ? '1' : '0')
          .Append('|');

        foreach (var d in displays)
        {
            sb.Append(d.MonitorKey).Append(';');
        }
        sb.Append('|');
        if (sleepingMonitors is not null)
        {
            foreach (var s in sleepingMonitors.OrderBy(x => x, StringComparer.OrdinalIgnoreCase))
            {
                sb.Append(s).Append(';');
            }
        }
        return sb.ToString();
    }

    private static void SetAll(Dictionary<string, string?> map, string reason)
    {
        foreach (var key in map.Keys.ToList())
        {
            map[key] = reason;
        }
    }
}
