# Changelog

All notable changes to CalmSaver are documented in this file.

## [0.1.3] - 2026-12-29

### Fixed

- Closing the settings window no longer stops a screensaver that runs on another display. The screensaver window took the keyboard focus, so the next click or key press woke it.

### Changed

- The Mac and Linux test versions are now 0.1.3 too. They have the lighter scenes and also close their browser when nothing is on screen. On GitHub's test machines, waiting takes about 30 to 45 MB on a Mac and about 100 MB on Linux.

## [0.1.2] - 2026-12-28

### Added

- New tab extension for Chrome and Edge, in `src/NewTab`. It shows a scene and a clock on every new tab and asks for no permissions. Build it with `packaging/build-newtab.ps1`. It is not in the Chrome Web Store yet.

### Changed

- CalmSaver closes its browser when no screensaver or settings window is open. Waiting in the tray now takes about 12 to 22 MB of memory in one process. It was about 118 MB in nine processes.
- `scanning-ribbons` needs about a quarter of the GPU time it did, and `elevation-horizon` about 40%. The picture is the same.
- The screen stays black for about half a second before the lines appear, because the browser starts at that moment.

## [0.1.1] - 2026-12-26

### Added

- Four scenes: `shoreline`, `low-sun`, `rain-on-still-water` and `moon-over-water`. There are eight now.
- Installer for the current user, with an uninstaller. The zip is still available.
- About page with the version, credits and links.
- **Check for updates** button. It asks GitHub for the list of releases only when clicked.
- Icon for the app file and its shortcuts.

### Changed

- License changed from MIT to GPL-3.0.
- Playing media keeps only the display that shows the player awake. A minimized or covered player keeps none. Before, any playing media kept every display awake.
- Moved from .NET 8, which no longer gets security updates, to .NET 10.

### Fixed

- Overlays and the settings preview recover after repeated GPU crashes. They used to stay black until CalmSaver restarted.
- An overlay shown while the GPU is still recovering from a crash now starts its animation.
- Switching scenes while an overlay is loading always ends on the scene picked last.
- A centered clock is no longer cut off in the settings preview.
- Single pixels no longer flicker once in a while in the original four scenes.

### Removed

- Unused pending-config code in the overlay window.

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
- Ignored maximized desktop windows that have a title bar in the fullscreen guard, cached guard evaluation (2.5 s) with a single process snapshot, and ignored stale pre-boot mic/camera registry entries.
- Switched Settings status refresh to lightweight `statusUpdate` messages so sliders do not snap back mid-drag.
- Changed default global shortcut from `Ctrl+Alt+S` to `Ctrl+Shift+Alt+S` to avoid `AltGr+S` conflicts, and keyed monitor configs by `monitorDevicePath`.
- Added WebView2 `ProcessFailed` recovery (resending `show` after `RenderProcessExited`, recreating sleeping overlays after `BrowserProcessExited`, and keeping `GpuProcessExited` alive for WebGL context restore), session lock pause, DPI scaling on Settings and Identify banners, a 256 KB cap on local `crash.log`, and `Directory.Build.targets` to clear `MSB3277` warnings.
- Fixed status-timer `long.MinValue` overflow so live monitor status updates tick every 900 ms, synced tray startup toggles with Settings, allowed borderless maximized fullscreen windows to hold sleep off, and improved WebGL2 frame-budget pacing and scene render-scale forwarding.
- Removed compact preview HUD overlap and clipped bounding edges on the overlay radial scrim.
