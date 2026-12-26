# CalmSaver for Mac

For macOS 14 or later, on Apple and Intel chips. It shares the scenes, clocks and settings page with the Windows version.

## Install

1. Unzip `CalmSaver-v...-mac.zip` and move **CalmSaver** to the Applications folder.
2. Open it. macOS blocks it the first time, because the app is not signed with a paid Apple account.
3. Go to **System Settings**, **Privacy & Security**, scroll down and choose **Open Anyway**.
4. CalmSaver lives in the menu bar, at the top right.

It needs no extra permissions.

## What is different from Windows

- **Video** keeps the display with its window awake. Music alone does not.
- The shortcut is `Control+Option+Shift+S`.
- There is no presentation check, because macOS has no such signal.

## Build and test

```bash
swift test --package-path mac   # rules for idle time, windows and settings
bash mac/build.sh               # makes mac/dist/CalmSaver.app and the zip
mac/dist/CalmSaver.app/Contents/MacOS/CalmSaver --self-test /tmp/calmsaver
```

The self-test runs the real app with its own settings file. It tries every scene, sleeping and waking, and saves pictures.
