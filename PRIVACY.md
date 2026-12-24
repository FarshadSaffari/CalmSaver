# Privacy Policy for CalmSaver

Effective date: 2026-12-21

CalmSaver runs on your Windows PC. It has no account and no server.

## Data collection

CalmSaver's own code does not collect, transmit, or share any personal data, telemetry, usage analytics, crash reports, or device identifiers, and makes zero outbound network requests.

CalmSaver uses the system-provided Microsoft Edge WebView2 Runtime to render its settings window and screensaver shaders locally. Microsoft manages updates and runtime diagnostics for WebView2 under Microsoft's privacy terms.

## Local files stored on your device

- `%APPDATA%\CalmSaver\config.json` stores your display timeouts, selected scenes, overlay preferences, guard toggles, and startup setting.
- `%APPDATA%\CalmSaver\config.json.corrupt` holds a local backup copy if `config.json` ever fails to parse on startup.
- `%LOCALAPPDATA%\CalmSaver\crash.log` stores local-only unhandled exception details (capped at 256 KB and never transmitted).
- `%LOCALAPPDATA%\CalmSaver\WebView2\` holds standard Microsoft Edge WebView2 browser profile cache files used to render the settings window and screensaver shaders locally.

Uninstalling or deleting CalmSaver removes the program, and you can delete those two folders at any time to clear all saved preferences.

## System signals read in memory

To decide when a monitor is idle or should stay awake, CalmSaver reads the following Windows signals strictly in memory on your PC and never logs or uploads them:

- Display layout and refresh rate (`EnumDisplayMonitors`, `QueryDisplayConfig`).
- Last input timestamp (`GetLastInputInfo`), cursor coordinates (`GetCursorPos`), and focused window bounds to match activity to the right monitor.
- Window bounds and presentation flags (`SHQueryUserNotificationState`) to pause during fullscreen apps or presentations.
- Windows media playback status (`GlobalSystemMediaTransportControlsSessionManager`) to avoid blanking while audio or video is playing.
- Windows microphone and camera active-use flags (`CapabilityAccessManager\ConsentStore`) to detect open voice or video calls without recording audio, video, or app names.

## Contact

Questions or privacy concerns can be opened as an issue on the CalmSaver GitHub repository.
