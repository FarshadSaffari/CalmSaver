using System.Runtime.InteropServices;
using CalmSaver.Models;
using CalmSaver.Native;

namespace CalmSaver.Services;

public sealed class DisplayService
{
    public IReadOnlyList<DisplayInfo> GetDisplays()
    {
        var metadata = GetMonitorMetadataByGdiDevice();
        var rawMonitors = new List<(string DeviceName, bool IsPrimary, Win32.RECT Bounds, int RefreshHz)>();

        Win32.EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero, (IntPtr hMon, IntPtr _, ref Win32.RECT _, IntPtr _) =>
        {
            var mi = new Win32.MONITORINFOEX
            {
                cbSize = Marshal.SizeOf<Win32.MONITORINFOEX>()
            };

            if (!Win32.GetMonitorInfo(hMon, ref mi))
            {
                return true;
            }

            int hz = 60;
            var devMode = new Win32.DEVMODE
            {
                dmSize = (short)Marshal.SizeOf<Win32.DEVMODE>()
            };
            if (Win32.EnumDisplaySettings(mi.szDevice, Win32.ENUM_CURRENT_SETTINGS, ref devMode) && devMode.dmDisplayFrequency > 0)
            {
                hz = devMode.dmDisplayFrequency;
            }

            bool isPrimary = (mi.dwFlags & 1) != 0;
            rawMonitors.Add((mi.szDevice, isPrimary, mi.rcMonitor, hz));
            return true;
        }, IntPtr.Zero);

        rawMonitors.Sort((a, b) =>
        {
            if (a.IsPrimary != b.IsPrimary) return a.IsPrimary ? -1 : 1;
            int xCmp = a.Bounds.Left.CompareTo(b.Bounds.Left);
            return xCmp != 0 ? xCmp : a.Bounds.Top.CompareTo(b.Bounds.Top);
        });

        var result = new List<DisplayInfo>(rawMonitors.Count);
        for (int i = 0; i < rawMonitors.Count; i++)
        {
            var m = rawMonitors[i];
            int idx = i + 1;
            string name = $"Display {idx}";
            string monitorKey = m.DeviceName;

            if (metadata.TryGetValue(m.DeviceName, out var info))
            {
                if (!string.IsNullOrWhiteSpace(info.FriendlyName))
                {
                    name = info.FriendlyName;
                }
                if (!string.IsNullOrWhiteSpace(info.MonitorKey))
                {
                    monitorKey = info.MonitorKey;
                }
            }

            result.Add(new DisplayInfo(
                m.DeviceName,
                monitorKey,
                idx,
                name,
                m.IsPrimary,
                m.Bounds.Left,
                m.Bounds.Top,
                m.Bounds.Width,
                m.Bounds.Height,
                m.RefreshHz));
        }

        return result;
    }

    public static string? GetMonitorKeyForPoint(int x, int y, IReadOnlyList<DisplayInfo> displays)
    {
        string? gdi = GetMonitorDeviceForPoint(x, y);
        return ResolveMonitorKey(gdi, displays);
    }

    public static string? GetMonitorKeyForForegroundWindow(IReadOnlyList<DisplayInfo> displays)
    {
        string? gdi = GetMonitorDeviceForForegroundWindow();
        return ResolveMonitorKey(gdi, displays);
    }

    public static float GetDpiScaleForPoint(int x, int y)
    {
        try
        {
            IntPtr hMon = Win32.MonitorFromPoint(new Win32.POINT { X = x, Y = y }, Win32.MONITOR_DEFAULTTONEAREST);
            if (hMon != IntPtr.Zero && Win32.GetDpiForMonitor(hMon, 0, out uint dpiX, out _) == 0 && dpiX >= 96)
            {
                return Math.Clamp(dpiX / 96f, 1.0f, 3.0f);
            }
        }
        catch
        {
            // Fallback to 1.0x scaling when shcore is unavailable.
        }
        return 1.0f;
    }

    private static string? ResolveMonitorKey(string? deviceName, IReadOnlyList<DisplayInfo> displays)
    {
        if (string.IsNullOrEmpty(deviceName))
        {
            return null;
        }
        for (int i = 0; i < displays.Count; i++)
        {
            if (string.Equals(displays[i].DeviceName, deviceName, StringComparison.OrdinalIgnoreCase))
            {
                return displays[i].MonitorKey;
            }
        }
        return deviceName;
    }

    private static string? GetMonitorDeviceForPoint(int x, int y)
    {
        IntPtr hMon = Win32.MonitorFromPoint(new Win32.POINT { X = x, Y = y }, Win32.MONITOR_DEFAULTTONEAREST);
        return GetDeviceNameFromHandle(hMon);
    }

    private static string? GetMonitorDeviceForForegroundWindow()
    {
        IntPtr fg = Win32.GetForegroundWindow();
        if (fg == IntPtr.Zero)
        {
            return null;
        }
        IntPtr hMon = Win32.MonitorFromWindow(fg, Win32.MONITOR_DEFAULTTONEAREST);
        return GetDeviceNameFromHandle(hMon);
    }

    private static string? GetDeviceNameFromHandle(IntPtr hMonitor)
    {
        if (hMonitor == IntPtr.Zero)
        {
            return null;
        }

        var mi = new Win32.MONITORINFOEX
        {
            cbSize = Marshal.SizeOf<Win32.MONITORINFOEX>()
        };
        return Win32.GetMonitorInfo(hMonitor, ref mi) ? mi.szDevice : null;
    }

    private static Dictionary<string, (string FriendlyName, string MonitorKey)> GetMonitorMetadataByGdiDevice()
    {
        var map = new Dictionary<string, (string FriendlyName, string MonitorKey)>(StringComparer.OrdinalIgnoreCase);

        try
        {
            if (Win32.GetDisplayConfigBufferSizes(Win32.QDC_ONLY_ACTIVE_PATHS, out uint pathCount, out uint modeCount) != 0)
            {
                return map;
            }

            var paths = new Win32.DISPLAYCONFIG_PATH_INFO[pathCount];
            var modes = new Win32.DISPLAYCONFIG_MODE_INFO[modeCount];
            if (Win32.QueryDisplayConfig(Win32.QDC_ONLY_ACTIVE_PATHS, ref pathCount, paths, ref modeCount, modes, IntPtr.Zero) != 0)
            {
                return map;
            }

            for (int i = 0; i < pathCount; i++)
            {
                var path = paths[i];

                var sourceName = new Win32.DISPLAYCONFIG_SOURCE_DEVICE_NAME();
                sourceName.header.type = Win32.DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME;
                sourceName.header.size = (uint)Marshal.SizeOf<Win32.DISPLAYCONFIG_SOURCE_DEVICE_NAME>();
                sourceName.header.adapterId = path.sourceInfo.adapterId;
                sourceName.header.id = path.sourceInfo.id;

                if (Win32.DisplayConfigGetDeviceInfo(ref sourceName) != 0 || string.IsNullOrWhiteSpace(sourceName.viewGdiDeviceName))
                {
                    continue;
                }

                var targetName = new Win32.DISPLAYCONFIG_TARGET_DEVICE_NAME();
                targetName.header.type = Win32.DISPLAYCONFIG_DEVICE_INFO_GET_TARGET_NAME;
                targetName.header.size = (uint)Marshal.SizeOf<Win32.DISPLAYCONFIG_TARGET_DEVICE_NAME>();
                targetName.header.adapterId = path.targetInfo.adapterId;
                targetName.header.id = path.targetInfo.id;

                if (Win32.DisplayConfigGetDeviceInfo(ref targetName) == 0)
                {
                    string friendly = targetName.monitorFriendlyDeviceName?.Trim() ?? "";
                    string devPath = targetName.monitorDevicePath?.Trim() ?? "";
                    string key = !string.IsNullOrWhiteSpace(devPath) ? devPath : sourceName.viewGdiDeviceName;
                    map[sourceName.viewGdiDeviceName] = (friendly, key);
                }
            }
        }
        catch
        {
            // Fallback gracefully to Display N when DisplayConfig is unavailable.
        }

        return map;
    }
}
