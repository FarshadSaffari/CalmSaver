using CalmSaver.Native;

namespace CalmSaver.Services;

public sealed class HotkeyService : NativeWindow, IDisposable
{
    public const string ShortcutLabel = "Ctrl+Shift+Alt+S";
    private const int HotkeyId = 0xCA10;
    private bool _registered;

    public bool IsRegistered => _registered;
    public event EventHandler? HotkeyPressed;

    public HotkeyService()
    {
        CreateHandle(new CreateParams());
    }

    public void SetEnabled(bool enabled)
    {
        if (enabled && !_registered)
        {
            _registered = Win32.RegisterHotKey(
                Handle,
                HotkeyId,
                Win32.MOD_CONTROL | Win32.MOD_SHIFT | Win32.MOD_ALT | Win32.MOD_NOREPEAT,
                (uint)Keys.S);
        }
        else if (!enabled && _registered)
        {
            Win32.UnregisterHotKey(Handle, HotkeyId);
            _registered = false;
        }
    }

    protected override void WndProc(ref Message m)
    {
        if (m.Msg == Win32.WM_HOTKEY && m.WParam.ToInt32() == HotkeyId)
        {
            HotkeyPressed?.Invoke(this, EventArgs.Empty);
        }
        base.WndProc(ref m);
    }

    public void Dispose()
    {
        SetEnabled(false);
        DestroyHandle();
    }
}
