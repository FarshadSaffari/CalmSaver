#!/bin/bash
# Builds linux/dist/calmsaver_<version>_all.deb for Debian, Ubuntu, Linux Mint and similar systems.
set -euo pipefail
cd "$(dirname "$0")"
root=..
version=$(sed -n 's:.*<Version>\(.*\)</Version>.*:\1:p' "$root/src/CalmSaver/CalmSaver.csproj")
tree=$(mktemp -d)
share=$tree/usr/share

install -Dm755 /dev/stdin "$tree/usr/bin/calmsaver" <<'PY'
#!/usr/bin/python3
import sys
sys.path.insert(0, "/usr/lib/calmsaver")
from calmsaver.__main__ import main
sys.exit(main())
PY
install -d "$tree/usr/lib/calmsaver/calmsaver" "$share/calmsaver"
install -m644 calmsaver/*.py "$tree/usr/lib/calmsaver/calmsaver/"
cp -r "$root/src/CalmSaver/Web" "$share/calmsaver/Web"
echo "$version" > "$share/calmsaver/version"
install -Dm644 packaging/calmsaver.desktop "$share/applications/calmsaver.desktop"
install -Dm644 packaging/calmsaver.svg "$share/icons/hicolor/scalable/apps/calmsaver.svg"
install -Dm644 packaging/calmsaver-symbolic.svg "$share/icons/hicolor/scalable/apps/calmsaver-symbolic.svg"
install -Dm644 "$root/LICENSE" "$share/doc/calmsaver/copyright"
chmod -R u=rwX,go=rX "$tree"

install -Dm644 /dev/stdin "$tree/DEBIAN/control" <<CONTROL
Package: calmsaver
Version: $version
Architecture: all
Maintainer: Farshad Saffari <283344911+FarshadSaffari@users.noreply.github.com>
Section: x11
Priority: optional
Homepage: https://github.com/FarshadSaffari/CalmSaver
Depends: python3 (>= 3.10), python3-gi, python3-xlib, libxss1, gir1.2-gtk-3.0, gir1.2-webkit2-4.1
Recommends: gir1.2-ayatanaappindicator3-0.1, gir1.2-gtklayershell-0.1, pulseaudio-utils
Description: A calm screensaver for each display
 Each display has its own idle timer. The displays you are not using fade to
 slow black and white lines, and the one you are working on stays awake.
CONTROL
mkdir -p dist
dpkg-deb --root-owner-group --build "$tree" "dist/calmsaver_${version}_all.deb"
