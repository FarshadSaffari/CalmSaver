using System.Diagnostics;
using System.Text;
using CalmSaver.Models;
using CalmSaver.Native;

namespace CalmSaver.Services;

/// <summary>A playing media session, as reported by Windows.</summary>
public sealed record MediaSession(string AppId, string Title);

/// <summary>A top-level window. <paramref name="MonitorKey"/> is null while it is minimized, covered or hidden.</summary>
public sealed record MediaWindow(string? AppId, string ProcessName, uint ProcessId, string Title, bool IsTopmost, string? MonitorKey);

/// <summary>Finds the displays where a playing app is visible, so other displays can still sleep.</summary>
public static class MediaWindowMatcher
{
    private const int MinTitleLength = 4;
    private const double MinVisibleShare = 0.10; // A smaller visible part counts as covered.
    private const string FirefoxAppId = "308046B0AF4A39CB"; // Firefox reports a hash of its default install folder.

    public static HashSet<string> FindMonitors(IEnumerable<MediaSession> playing, IReadOnlyList<MediaWindow> windows)
    {
        var monitors = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (var session in playing)
        {
            var appWindows = FindAppWindows(session, windows);

            // A browser can have several windows. The one that shows the media usually has its title.
            var titled = appWindows.Where(w => ShowsTitle(w, session.Title)).ToList();
            var chosen = titled.Count > 0 ? titled : appWindows;

            // Picture-in-picture is a separate topmost window without that title.
            var pids = appWindows.Select(w => w.ProcessId).ToHashSet();
            var floating = windows.Where(w => w.IsTopmost && pids.Contains(w.ProcessId));

            monitors.UnionWith(chosen.Concat(floating).Select(w => w.MonitorKey).OfType<string>());
        }
        return monitors;
    }

    /// <summary>Lists the windows of other apps, including minimized and covered ones.</summary>
    public static List<MediaWindow> SnapshotWindows(IReadOnlyList<DisplayInfo> displays)
    {
        var windows = new List<MediaWindow>();
        var processes = new Dictionary<uint, (string Name, string? AppId)>();
        uint ownPid = (uint)Environment.ProcessId;
        var title = new StringBuilder(512);
        using var covered = new Region(Rectangle.Empty); // EnumWindows runs from the top window down.

        Win32.EnumWindows((hWnd, _) =>
        {
            Win32.GetWindowThreadProcessId(hWnd, out uint pid);
            if (pid == ownPid || !Win32.IsWindowVisible(hWnd))
            {
                return true;
            }

            long exStyle = Win32.GetWindowExStyle(hWnd);
            if ((exStyle & Win32.WS_EX_TRANSPARENT) != 0)
            {
                return true;
            }

            Rectangle? bounds = GetShownBounds(hWnd);
            string? monitorKey = bounds is { } b && IsUncovered(b, covered) ? FindMonitorKey(b, displays) : null;
            if (bounds is { } shown && (exStyle & Win32.WS_EX_LAYERED) == 0)
            {
                covered.Union(shown); // Layered windows can be see-through, so they cover nothing.
            }

            title.Clear();
            Win32.GetWindowText(hWnd, title, title.Capacity);
            if (title.Length == 0)
            {
                return true;
            }

            if (!processes.TryGetValue(pid, out var process))
            {
                process = DescribeProcess(pid);
                processes[pid] = process;
            }

            windows.Add(new MediaWindow(
                Win32.GetWindowAppId(hWnd) ?? process.AppId,
                process.Name,
                pid,
                title.ToString(),
                (exStyle & Win32.WS_EX_TOPMOST) != 0,
                monitorKey));
            return true;
        }, IntPtr.Zero);

        return windows;
    }

    private static List<MediaWindow> FindAppWindows(MediaSession session, IReadOnlyList<MediaWindow> windows)
    {
        var byAppId = windows.Where(w => string.Equals(w.AppId, session.AppId, StringComparison.OrdinalIgnoreCase)).ToList();
        if (byAppId.Count > 0)
        {
            return byAppId;
        }

        var byProcess = windows.Where(w => IsProcessOf(w.ProcessName, session.AppId)).ToList();
        return byProcess.Count > 0 ? byProcess : windows.Where(w => ShowsTitle(w, session.Title)).ToList();
    }

    // Classic apps report "vlc.exe", browsers report "Chrome" or "Chrome.<profile>".
    private static bool IsProcessOf(string processName, string appId) =>
        processName.Length > 0 &&
        (string.Equals(appId, processName, StringComparison.OrdinalIgnoreCase) ||
         appId.StartsWith(processName + ".", StringComparison.OrdinalIgnoreCase) ||
         (appId == FirefoxAppId && string.Equals(processName, "firefox", StringComparison.OrdinalIgnoreCase)));

    private static bool ShowsTitle(MediaWindow window, string mediaTitle) =>
        mediaTitle.Length >= MinTitleLength && window.Title.Contains(mediaTitle, StringComparison.OrdinalIgnoreCase);

    private static Rectangle? GetShownBounds(IntPtr hWnd)
    {
        bool cloaked = Win32.DwmGetWindowAttribute(hWnd, Win32.DWMWA_CLOAKED, out int state, sizeof(int)) == 0 && state != 0;
        if (cloaked || Win32.IsIconic(hWnd) || !Win32.GetWindowRect(hWnd, out var rect) || rect.Width <= 0 || rect.Height <= 0)
        {
            return null;
        }
        return Rectangle.FromLTRB(rect.Left, rect.Top, rect.Right, rect.Bottom);
    }

    private static bool IsUncovered(Rectangle bounds, Region covered)
    {
        using var visible = new Region(bounds);
        visible.Exclude(covered);
        using var identity = new System.Drawing.Drawing2D.Matrix();
        double visibleArea = visible.GetRegionScans(identity).Sum(r => (double)r.Width * r.Height);
        return visibleArea >= MinVisibleShare * bounds.Width * bounds.Height;
    }

    private static string? FindMonitorKey(Rectangle bounds, IReadOnlyList<DisplayInfo> displays)
    {
        string? best = null;
        long bestArea = 0;
        foreach (var d in displays)
        {
            var part = Rectangle.Intersect(bounds, new Rectangle(d.X, d.Y, d.Width, d.Height));
            long area = (long)part.Width * part.Height;
            if (area > bestArea)
            {
                bestArea = area;
                best = d.MonitorKey;
            }
        }
        return best;
    }

    private static (string Name, string? AppId) DescribeProcess(uint pid)
    {
        try
        {
            using var process = Process.GetProcessById((int)pid);
            return (process.ProcessName, Win32.GetProcessAppId(pid));
        }
        catch (Exception ex) when (ex is ArgumentException or InvalidOperationException)
        {
            return ("", null); // The process ended meanwhile.
        }
    }
}
