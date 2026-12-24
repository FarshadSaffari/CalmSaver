using CalmSaver.Models;

namespace CalmSaver.Services;

public sealed record IdleTickInput(
    long NowMs,
    IReadOnlyList<DisplayInfo> Displays,
    AppConfig Config,
    int CursorX,
    int CursorY,
    string? CursorMonitorKey,
    string? FocusedMonitorKey,
    uint LastInputTickCount,
    IReadOnlyDictionary<string, string?> MonitorBlockReasons);

public sealed record IdleTickResult(
    IReadOnlyList<DisplayInfo> DisplaysToSleep,
    IReadOnlyList<DisplayInfo> DisplaysToWake,
    IReadOnlyList<DisplaySnapshot> Snapshots);

public sealed class IdleTracker
{
    private sealed class MonitorState
    {
        public long LastActiveMs;
        public bool IsSleeping;
        public bool NotifiedSleeping;
        public bool ForcedSleep;
        public long SleepGraceUntilMs;
    }

    private readonly Dictionary<string, MonitorState> _states = new(StringComparer.OrdinalIgnoreCase);
    private bool _hasCursor;
    private int _anchorCursorX;
    private int _anchorCursorY;
    private int _prevRawCursorX;
    private int _prevRawCursorY;
    private bool _hasInputTick;
    private uint _lastInputTickCount;

    public void ForcePreview(string monitorKey, long nowMs, int graceMs = 450)
    {
        var state = GetOrCreateState(monitorKey, nowMs);
        state.IsSleeping = true;
        state.ForcedSleep = true;
        state.SleepGraceUntilMs = nowMs + graceMs;
    }

    public void ForceSleepIdle(IReadOnlyList<DisplayInfo> displays, AppConfig config, string? activeMonitorKey, long nowMs, int graceMs = 900)
    {
        int enabledCount = displays.Count(d => ConfigService.GetOrCreateMonitorConfig(config, d.MonitorKey).Enabled);
        foreach (var display in displays)
        {
            var mCfg = ConfigService.GetOrCreateMonitorConfig(config, display.MonitorKey);
            if (!mCfg.Enabled)
            {
                continue;
            }

            if (enabledCount > 1 && string.Equals(display.MonitorKey, activeMonitorKey, StringComparison.OrdinalIgnoreCase))
            {
                continue;
            }

            var state = GetOrCreateState(display.MonitorKey, nowMs);
            state.IsSleeping = true;
            state.ForcedSleep = true;
            state.SleepGraceUntilMs = nowMs + graceMs;
        }
    }

    public void WakeMonitor(string monitorKey, long nowMs)
    {
        var state = GetOrCreateState(monitorKey, nowMs);
        state.IsSleeping = false;
        state.ForcedSleep = false;
        state.LastActiveMs = nowMs;
    }

    public void WakeAll(long nowMs)
    {
        foreach (var state in _states.Values)
        {
            state.IsSleeping = false;
            state.ForcedSleep = false;
            state.LastActiveMs = nowMs;
        }
    }

    public bool HasAnySleeping => _states.Values.Any(s => s.IsSleeping);

    public IdleTickResult Update(IdleTickInput input)
    {
        bool cursorMoved = false;
        bool anyRawCursorDelta = false;
        if (!_hasCursor)
        {
            _anchorCursorX = input.CursorX;
            _anchorCursorY = input.CursorY;
            _prevRawCursorX = input.CursorX;
            _prevRawCursorY = input.CursorY;
            _hasCursor = true;
        }
        else
        {
            anyRawCursorDelta = input.CursorX != _prevRawCursorX || input.CursorY != _prevRawCursorY;
            _prevRawCursorX = input.CursorX;
            _prevRawCursorY = input.CursorY;

            if (Math.Abs(input.CursorX - _anchorCursorX) > 6 || Math.Abs(input.CursorY - _anchorCursorY) > 6)
            {
                // Keep anchor fixed until threshold is crossed so slow cursor movement is never lost.
                cursorMoved = true;
                _anchorCursorX = input.CursorX;
                _anchorCursorY = input.CursorY;
            }
        }

        bool newGlobalInput = _hasInputTick && input.LastInputTickCount != _lastInputTickCount;
        _lastInputTickCount = input.LastInputTickCount;
        _hasInputTick = true;

        var toSleep = new List<DisplayInfo>();
        var toWake = new List<DisplayInfo>();
        var snapshots = new List<DisplaySnapshot>(input.Displays.Count);

        foreach (var display in input.Displays)
        {
            var state = GetOrCreateState(display.MonitorKey, input.NowMs);
            var mCfg = ConfigService.GetOrCreateMonitorConfig(input.Config, display.MonitorKey);

            bool isCursorOnThis = string.Equals(display.MonitorKey, input.CursorMonitorKey, StringComparison.OrdinalIgnoreCase);
            bool isFocusedOnThis = string.Equals(display.MonitorKey, input.FocusedMonitorKey ?? input.CursorMonitorKey, StringComparison.OrdinalIgnoreCase);
            bool activityOnThis = (cursorMoved && isCursorOnThis) || (newGlobalInput && !anyRawCursorDelta && isFocusedOnThis);

            if (activityOnThis)
            {
                if (!state.IsSleeping || input.NowMs >= state.SleepGraceUntilMs)
                {
                    state.LastActiveMs = input.NowMs;
                    if (state.IsSleeping)
                    {
                        state.IsSleeping = false;
                        state.ForcedSleep = false;
                    }
                }
            }

            string? blockReason = input.MonitorBlockReasons.TryGetValue(display.MonitorKey, out var reason) ? reason : null;
            int timeoutSec = Math.Max(5, mCfg.TimeoutSeconds);
            long timeoutMs = timeoutSec * 1000L;
            string uiState;

            if (!mCfg.Enabled && !state.ForcedSleep)
            {
                state.IsSleeping = false;
                state.LastActiveMs = input.NowMs;
                uiState = "disabled";
            }
            else if (input.Config.GlobalPaused && !state.ForcedSleep)
            {
                state.IsSleeping = false;
                state.LastActiveMs = input.NowMs;
                uiState = "paused";
            }
            else if (blockReason is not null && !state.ForcedSleep)
            {
                state.IsSleeping = false;
                state.LastActiveMs = input.NowMs;
                uiState = "blocked";
            }
            else if (state.IsSleeping)
            {
                uiState = "sleeping";
            }
            else
            {
                long idleMs = Math.Max(0L, input.NowMs - state.LastActiveMs);
                if (idleMs >= timeoutMs)
                {
                    state.IsSleeping = true;
                    state.ForcedSleep = false;
                    state.SleepGraceUntilMs = input.NowMs + 600L;
                    uiState = "sleeping";
                }
                else
                {
                    uiState = idleMs >= 5000L ? "idle" : "active";
                }
            }

            if (state.IsSleeping && !state.NotifiedSleeping)
            {
                state.NotifiedSleeping = true;
                toSleep.Add(display);
            }
            else if (!state.IsSleeping && state.NotifiedSleeping)
            {
                state.NotifiedSleeping = false;
                toWake.Add(display);
            }

            int snapshotIdle = uiState is "disabled" or "paused" or "blocked"
                ? 0
                : (int)Math.Max(0L, (input.NowMs - state.LastActiveMs) / 1000L);

            snapshots.Add(new DisplaySnapshot(
                display.DeviceName,
                display.MonitorKey,
                display.Index,
                display.FriendlyName,
                display.IsPrimary,
                display.X,
                display.Y,
                display.Width,
                display.Height,
                display.RefreshHz,
                uiState,
                snapshotIdle,
                timeoutSec,
                blockReason));
        }

        var activeSet = new HashSet<string>(input.Displays.Select(d => d.MonitorKey), StringComparer.OrdinalIgnoreCase);
        foreach (var staleKey in _states.Keys.Where(k => !activeSet.Contains(k)).ToList())
        {
            _states.Remove(staleKey);
        }

        return new IdleTickResult(toSleep, toWake, snapshots);
    }

    public bool IsSleeping(string monitorKey) =>
        _states.TryGetValue(monitorKey, out var s) && s.IsSleeping;

    public HashSet<string> GetSleepingMonitors() =>
        _states.Where(kvp => kvp.Value.IsSleeping)
            .Select(kvp => kvp.Key)
            .ToHashSet(StringComparer.OrdinalIgnoreCase);

    private MonitorState GetOrCreateState(string monitorKey, long nowMs)
    {
        if (!_states.TryGetValue(monitorKey, out var state))
        {
            state = new MonitorState { LastActiveMs = nowMs };
            _states[monitorKey] = state;
        }
        return state;
    }
}
