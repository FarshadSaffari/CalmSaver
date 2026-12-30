# CalmSaver

> **In development.** `v0.1.3` is an early version. You can [download it](https://github.com/FarshadSaffari/CalmSaver/releases) or build it from source.

CalmSaver is a screensaver for desks with more than one monitor. Each display has its own idle timer. The screens you are not using fade to black-and-white topographic lines, and the one you are working on stays awake.

CalmSaver is a project by FS Kynd, a small design practice for calm technology.

![CalmSaver settings window](docs/screenshots/settings-ui.png)

## Download

1. Get `CalmSaver-v0.1.3-win-x64-setup.exe` from the [releases page](https://github.com/FarshadSaffari/CalmSaver/releases) and open it. It installs for your user only, so it needs no administrator rights.
2. Windows may show a blue warning, because the app is not signed. Choose **More info**, then **Run anyway**.
3. CalmSaver lives in the system tray, next to the clock.

You don't need to install .NET. If you prefer not to install anything, there is a zip too: unzip the whole folder and open `CalmSaver.exe`.

To update, open **About** in the settings window and click **Check for updates**. If there is a newer version, it opens the download page. Quit CalmSaver from the tray, then run the new installer over the old version. Your settings stay.

### Mac and Linux (test versions)

There are first test versions for Mac and Linux on the [0.1.1 release page](https://github.com/FarshadSaffari/CalmSaver/releases/tag/v0.1.1). They pass automated tests, but nobody has tried them on a real Mac or Linux PC yet. If something does not work, please [open an issue](https://github.com/FarshadSaffari/CalmSaver/issues).

- **Mac** (macOS 14 or later): `CalmSaver-v0.1.1-mac-test.zip`. macOS blocks it the first time, so read [how to install it](https://github.com/FarshadSaffari/CalmSaver/blob/mac/mac/README.md#install).
- **Linux** (Ubuntu 22.04 or later, Debian 12 or later, Linux Mint): `CalmSaver-v0.1.1-linux-test.deb`. On Ubuntu's standard desktop, any input wakes all the screens. See [what works where](https://github.com/FarshadSaffari/CalmSaver/blob/mac/linux/README.md#what-works-where).

The rest of this page is about the Windows version.

### New tab extension (not in a store yet)

The same scenes and a clock on every new tab in Chrome or Edge. It asks for no permissions. To try it, run `packaging\build-newtab.ps1`, open `chrome://extensions` or `edge://extensions`, turn on **Developer mode**, choose **Load unpacked** and pick `dist\CalmSaver-NewTab`. It has been tested in Edge only.

## Why it exists

I built CalmSaver to protect any screen, and also to help me focus on the main one. There is more about it, with a short video, on [my website](https://www.farshad-saffari.com/index.php/portfolio/calmsaver/).

A normal Windows screensaver starts only when the whole PC is idle, and any input wakes every screen at once. So on a desk with OLED monitors, the second screen keeps showing the same static windows while you work on the first one.

You can put the second monitor to sleep instead. But over DisplayPort, Windows often treats it as unplugged and moves your open windows to the other screen.

CalmSaver leaves the monitor connected. It puts a fullscreen window over the idle display, and that window never takes keyboard focus. The app lives in the system tray, and closing the settings window sends it back there.

## The calm part

[FS Kynd](https://www.farshad-saffari.com/index.php/fs-kynd-philosophy/) builds on an existing idea, calm technology: a thing stays at the edge of your attention and moves to the center only when you need it. In CalmSaver that gives a few plain rules:

- It plays no sounds and shows no notifications.
- The scenes are black and white, and they move slowly.
- It never takes the keyboard from the window you are typing in.
- Move the mouse to a sleeping screen and it wakes up.
- You decide when each screen sleeps, and you can pause all of it.

## Scenes and overlays

There are eight scenes. Each one is a GLSL ES 3.00 shader, drawn with WebGL2 inside WebView2:

![Eight monochrome scenes drawn in lines](docs/screenshots/scenes-overview.png)

| Scene | What it renders |
|---|---|
| `cartographic-drift` | Top-down two-tier contour map over slowly drifting domain-warped waves |
| `elevation-horizon` | Low-angle 3D perspective over rolling wave ridges with horizontal contour slices |
| `scanning-ribbons` | Back-to-front occluded parallel wave ridgelines |
| `silken-interference` | Dense dual-warped wave contours where steep slopes glow brighter than troughs |
| `shoreline` | A beach from above. Weak waves squeeze the lines and fade out before a still shore |
| `low-sun` | Contour lines lit like an old relief map, with a sun that moves around slowly |
| `rain-on-still-water` | Rings around slow drops that join their neighbors |
| `moon-over-water` | A slow moon drawn in level lines, with its light on the sea |

You can put a clock on top, set separately for each display:

| Digital time + monthly calendar | Analog dial |
|---|---|
| ![Elevation Horizon with digital clock and calendar](docs/screenshots/elevation-digital-calendar.png) | ![Scanning Ribbons with analog clock](docs/screenshots/ribbons-analog-clock.png) |

The clock can sit at the bottom left, center or bottom right, in 12-hour or 24-hour time, with or without seconds. It drifts slowly, by up to 14 pixels, to spread the wear on OLED panels. Dates are in English for now, weeks start on Monday, and the format is `Mon, Dec 21`.

## When a display sleeps and wakes

Moving the mouse wakes only the display under the pointer. If you type or scroll without moving the mouse, the display with the focused window stays awake and the others keep counting down.

Press `Ctrl+Shift+Alt+S`, or use the tray menu, to put the inactive displays to sleep now or wake the sleeping ones.

CalmSaver also keeps displays awake when:

- an app is fullscreen on that display (a normal maximized window does not count)
- music or video is playing in a window you can see on that display (a minimized or covered player does not count)
- Windows is in presentation mode, or a 3D app is fullscreen
- the microphone or camera is in use
- OBS, Streamlabs or XSplit is open

The first two checks are per display. The others keep every display awake. You can turn each check off in settings.

Scenes run at 30 FPS by default, and you can choose 60 or the native rate of the display. `elevation-horizon` and `scanning-ribbons` are the heavy ones, so they render at 67% resolution to use less GPU power.

While no screen sleeps and settings are closed, CalmSaver is one small process: 12 to 22 MB of memory on the PC it was tested on. The part that draws the lines starts when a screen goes to sleep, so the screen is black for about half a second first.

## Current status (`v0.1.3`)

What has been tested so far:

- It builds and runs on Windows 11 with 0 warnings.
- 20 unit tests pass. They cover the idle timer, the keep-awake checks, the config file, scene loading, media players and the version check.
- All eight scenes were checked in the app, and both clocks in headless Chromium.
- Overlays land in the right place on two monitors with different scaling (100% and 125%).
- The animation comes back after five GPU crashes in a row.
- The installer installs, updates and removes the app.

### Not tested yet

- Unplugging a monitor while it sleeps.
- Running for many hours.

### Later

- A Microsoft Store version (MSIX).
- Your own scenes, loaded from `%APPDATA%\CalmSaver\scenes`.
- A pure black mode for OLED, and more scene presets.

## Requirements

- Windows 10 (build 19041 or later) or Windows 11
- Microsoft Edge WebView2 Runtime (included on Windows 11)
- [.NET 10 SDK](https://dotnet.microsoft.com/download/dotnet/10.0) (only to build from source)

## Build, test, and run

```powershell
dotnet build CalmSaver.sln -c Release
dotnet test CalmSaver.sln -c Release --no-build
```

Launch the app:

```powershell
.\src\CalmSaver\bin\Release\net10.0-windows10.0.19041.0\CalmSaver.exe
```

Command-line flags:

- `--minimized` starts in the system tray without opening settings.
- `--self-test` checks the displays, scenes, config file and keep-awake checks, then exits.

To make a portable folder that runs without installing .NET:

```powershell
dotnet publish src\CalmSaver\CalmSaver.csproj -c Release -r win-x64 --self-contained true -o dist\CalmSaver-win-x64
```

## Adding a new scene

Each scene is a folder in `src/CalmSaver/Web/scenes/<scene-id>/` with a `manifest.json` and a `shader.glsl`. The sliders in the settings window come from the manifest. [CONTRIBUTING.md](CONTRIBUTING.md) has the list of uniforms and the GLSL rules.

## Privacy and license

CalmSaver connects to the internet only when you click **Check for updates**, and then it only asks GitHub for the list of releases. Your settings stay on your PC in `%APPDATA%\CalmSaver\config.json`. The windows are drawn by Microsoft Edge WebView2, which Microsoft updates separately. See [PRIVACY.md](PRIVACY.md).

Copyright (C) 2026 Farshad Saffari. CalmSaver is free software under the GNU General Public License, version 3 (GPL-3.0). You can use, change and share it. If you share a changed version, you must share its source code under the same license. See [LICENSE](LICENSE).
