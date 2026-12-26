# CalmSaver for Linux

It shares the scenes, clocks and settings page with the Windows version.

## Install

For Ubuntu 22.04 or later, Debian 12 or later, Linux Mint and similar systems:

```bash
sudo apt install ./calmsaver_*_all.deb
```

Then start **CalmSaver** from the app menu. It lives in the tray.

To remove it: `sudo apt remove calmsaver`. Settings stay in `~/.config/CalmSaver`.

## What works where

| Desktop | How it works |
|---|---|
| X11 (many Linux Mint, XFCE and MATE systems) | Like on Windows: each display sleeps on its own, and only the one you use wakes up |
| GNOME on Wayland (standard on Ubuntu) | Each display has its own timer, but any input wakes all of them |
| KDE Plasma on Wayland | Should work like GNOME. Not tested yet |
| Other Wayland desktops, such as Sway or Hyprland | Not supported |

Wayland does not tell apps where the pointer is, so CalmSaver cannot know which display you are using. The keyboard shortcut (`Ctrl+Shift+Alt+S`) also works only on X11.

There is no camera check on Linux, only one for the microphone.

## Build and test

```bash
python3 linux/tests/test_core.py   # rules for idle time, windows and settings
bash linux/build-deb.sh            # makes linux/dist/calmsaver_..._all.deb
calmsaver --self-test /tmp/calmsaver
```

The self-test runs the real app with its own settings file. It needs a test desktop and `xdotool`, `imagemagick` and `python3-gi-cairo`.
