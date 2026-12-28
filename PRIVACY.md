# Privacy Policy for CalmSaver

Effective date: 2026-12-26

CalmSaver runs on your Windows PC. It has no account and no server.

## Data collection

CalmSaver's own code does not collect, transmit, or share any personal data, telemetry, usage analytics, crash reports, or device identifiers.

It makes one network request, and only when you click **Check for updates** in the settings window. That request asks GitHub (`api.github.com`) for the public list of CalmSaver releases. It sends the app name `CalmSaver` and no information about you or your PC. Like any website you visit, GitHub sees your IP address, and GitHub's own privacy terms apply.

CalmSaver uses the system-provided Microsoft Edge WebView2 Runtime to render its settings window and screensaver shaders locally. Microsoft manages updates and runtime diagnostics for WebView2 under Microsoft's privacy terms.

## Local files stored on your device

- `%APPDATA%\CalmSaver\config.json` stores your display timeouts, selected scenes, overlay preferences, guard toggles, and startup setting.
- `%APPDATA%\CalmSaver\config.json.corrupt` holds a local backup copy if `config.json` ever fails to parse on startup.
- `%LOCALAPPDATA%\CalmSaver\crash.log` stores local-only unhandled exception details (capped at 256 KB and never transmitted).
- `%LOCALAPPDATA%\CalmSaver\WebView2\` holds standard Microsoft Edge WebView2 browser profile cache files used to render the settings window and screensaver shaders locally.

Uninstalling CalmSaver removes the program and the `WebView2` cache folder. Your settings stay in case you install it again. You can delete those two folders at any time to clear everything.

## System signals read in memory

To decide when a monitor is idle or should stay awake, CalmSaver reads the following Windows signals strictly in memory on your PC and never logs or uploads them:

- Display layout and refresh rate (`EnumDisplayMonitors`, `QueryDisplayConfig`).
- Last input timestamp (`GetLastInputInfo`), cursor coordinates (`GetCursorPos`), and focused window bounds to match activity to the right monitor.
- Window bounds and presentation flags (`SHQueryUserNotificationState`) to pause during fullscreen apps or presentations.
- Windows media playback status (`GlobalSystemMediaTransportControlsSessionManager`) to avoid blanking while audio or video is playing. To find the display that shows the player, CalmSaver compares the app and title of the playing media with open windows (`EnumWindows`, `GetWindowText`).
- Windows microphone and camera active-use flags (`CapabilityAccessManager\ConsentStore`) to detect open voice or video calls without recording audio, video, or app names.

## Mac and Linux test versions

They follow the same rules: no account, no data collection, and one request to GitHub only when you click **Check for updates**. They use the system's own web view (WebKit) instead of WebView2. Your settings are in `~/Library/Application Support/CalmSaver/` on a Mac and in `~/.config/CalmSaver/` on Linux.

To decide when a display should stay awake, they read the same kind of signals from macOS or Linux, in memory only: displays, input activity, window positions, media playback and microphone use (and camera use on a Mac).

## Contact

Questions or privacy concerns can be opened as an issue on the CalmSaver GitHub repository.
