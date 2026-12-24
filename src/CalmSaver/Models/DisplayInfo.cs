namespace CalmSaver.Models;

public sealed record DisplayInfo(
    string DeviceName,
    string MonitorKey,
    int Index,
    string FriendlyName,
    bool IsPrimary,
    int X,
    int Y,
    int Width,
    int Height,
    int RefreshHz)
{
    public bool ContainsPoint(int px, int py) =>
        px >= X && px < X + Width && py >= Y && py < Y + Height;
}
