using CalmSaver.Models;
using CalmSaver.Native;
using CalmSaver.Services;

namespace CalmSaver.UI;

internal sealed class IdentifyBannerForm : Form
{
    private readonly DisplayInfo _display;
    private readonly float _dpiScale;
    private readonly System.Windows.Forms.Timer _closeTimer;

    public IdentifyBannerForm(DisplayInfo display)
    {
        _display = display;
        _dpiScale = DisplayService.GetDpiScaleForPoint(display.X + display.Width / 2, display.Y + display.Height / 2);

        FormBorderStyle = FormBorderStyle.None;
        ShowInTaskbar = false;
        StartPosition = FormStartPosition.Manual;
        BackColor = Color.FromArgb(14, 15, 16);
        Size = new Size((int)Math.Round(340 * _dpiScale), (int)Math.Round(176 * _dpiScale));
        TopMost = true;
        DoubleBuffered = true;

        _closeTimer = new System.Windows.Forms.Timer { Interval = 2200 };
        _closeTimer.Tick += (_, _) =>
        {
            _closeTimer.Stop();
            Close();
        };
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

    public void ShowCentered()
    {
        int x = _display.X + (_display.Width - Width) / 2;
        int y = _display.Y + (_display.Height - Height) / 2;
        Bounds = new Rectangle(x, y, Width, Height);
        Show();
        Win32.SetWindowPos(
            Handle,
            Win32.HWND_TOPMOST,
            x,
            y,
            Width,
            Height,
            Win32.SWP_NOACTIVATE | Win32.SWP_SHOWWINDOW | Win32.SWP_NOOWNERZORDER);
        _closeTimer.Start();
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        base.OnPaint(e);
        var g = e.Graphics;
        g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;

        using var borderPen = new Pen(Color.FromArgb(62, 65, 72), Math.Max(1f, _dpiScale));
        g.DrawRectangle(borderPen, 0, 0, Width - 1, Height - 1);

        using var numFont = new Font("Segoe UI", 56f * _dpiScale, FontStyle.Regular, GraphicsUnit.Pixel);
        using var nameFont = new Font("Segoe UI", 14f * _dpiScale, FontStyle.Regular, GraphicsUnit.Pixel);
        using var metaFont = new Font("Segoe UI", 12f * _dpiScale, FontStyle.Regular, GraphicsUnit.Pixel);

        using var primaryBrush = new SolidBrush(Color.FromArgb(242, 242, 240));
        using var secondaryBrush = new SolidBrush(Color.FromArgb(141, 144, 150));

        float padX = 16f * _dpiScale;
        var centerFormat = new StringFormat { Alignment = StringAlignment.Center };
        g.DrawString(_display.Index.ToString(), numFont, primaryBrush, new RectangleF(0, 18f * _dpiScale, Width, 74f * _dpiScale), centerFormat);
        g.DrawString(_display.FriendlyName, nameFont, primaryBrush, new RectangleF(padX, 102f * _dpiScale, Width - padX * 2, 26f * _dpiScale), centerFormat);

        string meta = _display.IsPrimary
            ? $"{_display.Width} x {_display.Height}  @  {_display.RefreshHz} Hz  (Primary)"
            : $"{_display.Width} x {_display.Height}  @  {_display.RefreshHz} Hz";
        g.DrawString(meta, metaFont, secondaryBrush, new RectangleF(padX, 130f * _dpiScale, Width - padX * 2, 24f * _dpiScale), centerFormat);
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing)
        {
            _closeTimer.Dispose();
        }
        base.Dispose(disposing);
    }
}
