#!/bin/bash
# Builds CalmSaver.app for Apple and Intel Macs into mac/dist. Needs Xcode or its command line tools.
set -euo pipefail
cd "$(dirname "$0")"
root=..
version=$(sed -n 's:.*<Version>\(.*\)</Version>.*:\1:p' "$root/src/CalmSaver/CalmSaver.csproj")
app=dist/CalmSaver.app

swift build -c release --arch arm64 --arch x86_64
binary=$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/CalmSaver

rm -rf dist
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binary" "$app/Contents/MacOS/CalmSaver"
strip -x "$app/Contents/MacOS/CalmSaver"
cp -R "$root/src/CalmSaver/Web" "$app/Contents/Resources/Web"
cp "$root/LICENSE" "$app/Contents/Resources/LICENSE.txt"
sed "s/@VERSION@/$version/g" Info.plist > "$app/Contents/Info.plist"

iconset=$(mktemp -d)/CalmSaver.iconset
mkdir -p "$iconset"
for size in 16 32 128 256 512; do
  sips -z $size $size icon.png --out "$iconset/icon_${size}x${size}.png" > /dev/null
  sips -z $((size * 2)) $((size * 2)) icon.png --out "$iconset/icon_${size}x${size}@2x.png" > /dev/null
done
iconutil -c icns "$iconset" -o "$app/Contents/Resources/CalmSaver.icns"

# An ad hoc signature: Apple chips refuse to run unsigned code. It does not remove the first-start warning.
codesign --force --options runtime --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
ditto -c -k --keepParent "$app" "dist/CalmSaver-v$version-mac.zip"
echo "Built dist/CalmSaver-v$version-mac.zip"
