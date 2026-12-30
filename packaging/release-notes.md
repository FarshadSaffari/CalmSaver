An early version of CalmSaver, by [FS Kynd](https://www.farshad-saffari.com/index.php/fs-kynd-philosophy/). It is still in development.

## Install
1. Download `CalmSaver-v0.1.3-win-x64-setup.exe` below and open it.
2. Windows may show a blue warning, because the app is not signed. Choose **More info**, then **Run anyway**.
3. CalmSaver lives in the system tray, next to the clock.

If you prefer not to install anything, download the zip, unzip the whole folder and open `CalmSaver.exe`.

Coming from an older version? Quit CalmSaver from the tray first. Your settings stay.

You need 64-bit Windows 10 (build 19041 or later) or Windows 11, and the Microsoft Edge WebView2 Runtime, which comes with Windows 11. You don't need to install .NET.

## Fixed
- Closing the settings window no longer stops a screensaver that runs on another screen.

## New since 0.1.1
- Much less memory. While it waits in the tray, CalmSaver now takes 12 to 22 MB instead of about 118 MB, measured on one PC.
- Scanning Ribbons needs about a quarter of the graphics power it did, and Elevation Horizon about 40%. They look the same.
- A new tab extension for Chrome and Edge, as source code for now. The [README](https://github.com/FarshadSaffari/CalmSaver#new-tab-extension-not-in-a-store-yet) says how to try it.

## Good to know
A screen that goes to sleep is black for about half a second before the lines appear, because the part that draws them starts only then.

## Mac and Linux
These are test versions. They pass automated tests, but nobody has tried them on a real Mac or Linux PC yet. If something does not work, please [open an issue](https://github.com/FarshadSaffari/CalmSaver/issues).

- **Mac** (macOS 14 or later): download `CalmSaver-v0.1.3-mac-test.zip`, unzip it and move CalmSaver to Applications. macOS blocks it the first time, because the app is not signed. Open **System Settings**, **Privacy & Security**, and choose **Open Anyway**.
- **Linux** (Ubuntu 22.04 or later, Debian 12 or later, Linux Mint): download `CalmSaver-v0.1.3-linux-test.deb`, open a terminal in that folder and run `sudo apt install ./CalmSaver-v0.1.3-linux-test.deb`. On Ubuntu's standard desktop, any input wakes all the screens. Sway and Hyprland are not supported.

They are lighter too. While they wait, they take about 30 to 45 MB on a Mac and about 100 MB on Linux, measured on GitHub's test machines. Before, it was 95 to 160 MB on a Mac and 480 to 720 MB on Linux.

Coming from 0.1.1? Quit CalmSaver first, then install the new one over it.

Their source code is in the [`mac-linux-test-0.1.3`](https://github.com/FarshadSaffari/CalmSaver/tree/mac-linux-test-0.1.3) tag.

Not tested yet: unplugging a monitor while it sleeps, and running for many hours.
