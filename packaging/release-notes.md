An early version of CalmSaver, by [FS Kynd](https://www.farshad-saffari.com/index.php/fs-kynd-philosophy/). It is still in development.

## Install
1. Download `CalmSaver-v0.1.1-win-x64-setup.exe` below and open it.
2. Windows may show a blue warning, because the app is not signed. Choose **More info**, then **Run anyway**.
3. CalmSaver lives in the system tray, next to the clock.

If you prefer not to install anything, download the zip, unzip the whole folder and open `CalmSaver.exe`.

Coming from 0.1.0? Quit CalmSaver from the tray first. Your settings stay.

You need 64-bit Windows 10 (build 19041 or later) or Windows 11, and the Microsoft Edge WebView2 Runtime, which comes with Windows 11. You don't need to install .NET.

## Mac and Linux (test versions)
These are first test versions. They pass automated tests, but nobody has tried them on a real Mac or Linux PC yet. If something does not work, please [open an issue](https://github.com/FarshadSaffari/CalmSaver/issues).

- **Mac** (macOS 14 or later): download `CalmSaver-v0.1.1-mac-test.zip`, unzip it and move CalmSaver to Applications. macOS blocks it the first time, because the app is not signed. Open **System Settings**, **Privacy & Security**, and choose **Open Anyway**.
- **Linux** (Ubuntu 22.04 or later, Debian 12 or later, Linux Mint): download `CalmSaver-v0.1.1-linux-test.deb`, open a terminal in that folder and run `sudo apt install ./CalmSaver-v0.1.1-linux-test.deb`. On Ubuntu's standard desktop, any input wakes all the screens. Sway and Hyprland are not supported.

Their source code is in the [`mac-linux-test-0.1.1`](https://github.com/FarshadSaffari/CalmSaver/tree/mac-linux-test-0.1.1) tag.

## New
- Four more scenes: Shoreline, Low Sun, Rain on Still Water and Moon Over Water. There are eight now.
- An installer.
- An About page with credits, links and a **Check for updates** button. It contacts GitHub only when you click it.

## Changed
- Music or video keeps only the screen that shows the player awake. A minimized or covered player no longer blocks the other screens.
- CalmSaver is now under the GPL-3.0 license.

## Fixed
- Screens no longer stay black after the graphics crash several times.
- Switching scenes while a screen is loading always shows the last one you picked.

Not tested yet: unplugging a monitor while it sleeps, and running for many hours.
