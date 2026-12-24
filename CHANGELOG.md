# Changelog

All notable changes to CalmSaver are documented in this file.

## [Unreleased]

Planned for 0.1.1:

- Recover the overlay animation after repeated GPU crashes.
- Fix a rare stale scene when switching scenes while an overlay is loading.

## [0.1.0] - 2026-12-21

### Added

- Windows system-tray application host (`TrayApplicationContext`) with no taskbar window when minimized or closed.
- Per-monitor idle tracker (`IdleTracker`) tracking pointer position and focused-window input independently per display.
- Four monochrome WebGL2 scenes (`cartographic-drift`, `elevation-horizon`, `scanning-ribbons`, `silken-interference`) with `manifest.json` parameter specs.
- Per-display overlays (`none`, `digital-calendar`, `analog`) with placement options, 12h/24h time, optional seconds, and slow pixel drift.
- Activity guards for per-display fullscreen apps, WinRT media sessions, presentation mode, mic/camera call status, and capture tools.
- Dark WebView2 settings studio with live 16:9 WebGL2 preview, scaled display layout map, per-scene sliders, frame-rate/render-scale settings, and `Ctrl+Shift+Alt+S` global shortcut.
- `--minimized` and `--self-test` CLI flags plus 10 xUnit tests covering idle/wake logic, slow mouse accumulation, guard blocking, stale capability session checks, config normalization/backup, and scene discovery.

### Fixed

- Prevented CalmSaver from tripping its own fullscreen and `QUNS_BUSY` presentation guards right after opening an overlay, and added a 600 ms settle grace on natural idle sleep.
- Ignored normal maximized desktop windows (`IsZoomed`) in the fullscreen guard, cached guard evaluation (2.5 s) with a single process snapshot, and ignored stale pre-boot mic/camera registry entries.
- Switched Settings status refresh to lightweight `statusUpdate` messages so sliders do not snap back mid-drag.
- Changed default global shortcut from `Ctrl+Alt+S` to `Ctrl+Shift+Alt+S` to avoid `AltGr+S` conflicts, and keyed monitor configs by `monitorDevicePath`.
- Added WebView2 `ProcessFailed` recovery (resending `show` after `RenderProcessExited`, recreating sleeping overlays after `BrowserProcessExited`, and keeping `GpuProcessExited` alive for WebGL context restore), session lock pause, DPI scaling on Settings and Identify banners, a 256 KB cap on local `crash.log`, and `Directory.Build.targets` to clear `MSB3277` warnings.
- Fixed status-timer `long.MinValue` overflow so live monitor status updates tick every 900 ms, synced tray startup toggles with Settings, allowed borderless maximized fullscreen windows to hold sleep off, and improved WebGL2 frame-budget pacing and scene render-scale forwarding.
- Removed compact preview HUD overlap and clipped bounding edges on the overlay radial scrim.
