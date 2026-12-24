# CalmSaver

> **In development.** `v0.1.0` is an early version you can build from source. Known issues are listed under [Planned for 0.1.1](#planned-for-011).

CalmSaver is a Windows system-tray screensaver for multi-monitor desks. Each display tracks its own idle timer, fading unused screens into black-and-white WebGL2 topographic lines while the monitor you are working on stays awake.

![CalmSaver settings window](docs/screenshots/settings-ui.png)

## Why it exists

Windows `.scr` screensavers only start when the entire PC goes idle, and any input wakes every screen at once. On a multi-monitor OLED or studio setup, that leaves secondary displays burning static UI while you work on the primary screen. Putting a secondary DisplayPort monitor to hardware sleep avoids burn-in, though Windows often shuffles open windows onto the remaining active screen when a monitor disconnects.

CalmSaver covers idle displays individually with non-activating fullscreen black overlays (`WS_EX_NOACTIVATE`) without disconnecting the monitor or stealing keyboard focus. Closing settings hides straight to the system tray with no taskbar icon.

## Scenes and overlays

CalmSaver ships with four monochrome GLSL ES 3.00 shaders rendered in WebView2:

![Four monochrome topographic wave scenes](docs/screenshots/scenes-overview.png)

| Scene | What it renders |
|---|---|
| `cartographic-drift` | Top-down two-tier contour map over slowly drifting domain-warped waves |
| `elevation-horizon` | Low-angle 3D perspective over rolling wave ridges with horizontal contour slices |
| `scanning-ribbons` | Back-to-front occluded parallel wave ridgelines |
| `silken-interference` | Dense dual-warped wave contours where steep slopes glow brighter than troughs |

Each display also has an independent overlay switch:

| Digital time + monthly calendar | Analog dial |
|---|---|
| ![Elevation Horizon with digital clock and calendar](docs/screenshots/elevation-digital-calendar.png) | ![Scanning Ribbons with analog clock](docs/screenshots/ribbons-analog-clock.png) |

Overlays support `bottom-left`, `center`, and `bottom-right` placement, 12-hour or 24-hour time, optional seconds, and slow pixel drift within a few pixels to spread OLED subpixel wear. Overlay dates currently use English weekday/month names, Monday-first calendar weeks, and `Mon, Dec 21` formatting.

## Idle detection and keep-awake guards

- Cursor movement wakes only the display under the pointer. Typing or scrolling without moving the mouse keeps the focused window's display awake while inactive displays keep counting down.
- Built-in guards hold sleep off automatically during fullscreen apps (per display, ignoring normal maximized windows), active Windows media playback, Windows presentation mode, active microphone or camera calls, and OBS/Streamlabs/XSplit screen capture. Note: media playback and fullscreen 3D checks apply across the session, so playing background music keeps all monitors awake unless that guard is toggled off.
- Shaders default to 30 FPS (configurable to 60 FPS or Native) and auto-scale to 67% resolution on heavy 3D shaders (`elevation-horizon`, `scanning-ribbons`) to keep GPU power low.
- Press `Ctrl+Shift+Alt+S` (or use the tray menu) to sleep inactive displays immediately or wake sleeping ones without interfering with `AltGr` keyboard shortcuts.

## Current status (`v0.1.0`)

Verified today:

- Built and tested on Windows 11 (`net8.0-windows10.0.19041.0`, WebView2 Runtime) with 0 warnings.
- 10 unit tests covering per-monitor idle sleep/wake, slow cursor accumulation, focused-window typing immunity, guard blocking, stale mic entry rejection, settle grace, config normalization/backup, and scene catalog loading.
- `--self-test` smoke check and headless Chromium verification across all four shaders and overlays.
- Live single-monitor and mixed-DPI multi-monitor overlay placement verified on Windows 11.

### Planned for 0.1.1

- Bring the animation back after two GPU crashes within seconds. Today the overlay stays black until CalmSaver restarts.
- Fix a rare case where switching scenes while an overlay is loading shows the previous scene until the next sleep.

### Later, or not yet verified on hardware

- Monitor hot-unplug while sleeping and multi-hour soak testing.
- MSIX packaging (`StartupTask`) for a Microsoft Store release.
- User scene directory under `%APPDATA%\CalmSaver\scenes` alongside the bundled scenes.
- Pure-black OLED mode and additional scene presets.

## Requirements

- Windows 10 (build 19041 or later) or Windows 11
- Microsoft Edge WebView2 Runtime (included on Windows 11)
- [.NET 8 SDK](https://dotnet.microsoft.com/download/dotnet/8.0) to build from source

## Build, test, and run

```powershell
dotnet build CalmSaver.sln -c Release
dotnet test CalmSaver.sln -c Release --no-build
```

Launch the app:

```powershell
.\src\CalmSaver\bin\Release\net8.0-windows10.0.19041.0\CalmSaver.exe
```

Useful command-line flags:

- `--minimized` starts directly in the system tray without opening settings.
- `--self-test` checks display enumeration, scene loading, config round-trip, and activity guards, then exits.

Create a self-contained portable folder for distribution:

```powershell
dotnet publish src\CalmSaver\CalmSaver.csproj -c Release -r win-x64 --self-contained true -o dist\CalmSaver-win-x64
```

## Adding a new scene

Scenes are loaded from `src/CalmSaver/Web/scenes/<scene-id>/`. Each folder holds a `manifest.json` file and a WebGL2 `shader.glsl` fragment shader. The settings window reads parameter sliders (`min`, `max`, `step`, `default`) directly from the manifest. See [CONTRIBUTING.md](CONTRIBUTING.md) for the exact uniform list and GLSL rules.

## Privacy and license

CalmSaver's own code makes zero network requests and stores configuration locally in `%APPDATA%\CalmSaver\config.json` (rendered inside the Microsoft Edge WebView2 Runtime). See [PRIVACY.md](PRIVACY.md) and [LICENSE](LICENSE) (MIT).
