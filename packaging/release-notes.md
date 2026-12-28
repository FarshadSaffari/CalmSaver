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
This version is for Windows only. The Mac and Linux test versions are still 0.1.1, on the [0.1.1 page](https://github.com/FarshadSaffari/CalmSaver/releases/tag/v0.1.1). If one of them tells you there is a newer version, you can ignore it for now.

Not tested yet: unplugging a monitor while it sleeps, and running for many hours.
