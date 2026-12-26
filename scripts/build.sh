#!/bin/bash
# Builds build/Hunch.app for Apple Silicon and Intel Macs.
# --install also puts it in /Applications and opens it. --dmg also makes build/Hunch.dmg to hand out.
# --local installs it as "Hunch Local", a separate app with its own settings, permissions and saved copies,
# so you can test a change while the released Hunch stays installed.
set -euo pipefail
cd "$(dirname "$0")/.."
archs=(--arch arm64 --arch x86_64)
swift build -c release "${archs[@]}"
bin="$(swift build -c release "${archs[@]}" --show-bin-path)/Hunch"
name=Hunch id=tech.sushant.hunch
if [[ "${1:-}" == "--local" ]]; then name="Hunch Local" id=tech.sushant.hunch.local; fi
app="build/$name.app"
rm -rf build && mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" build/Hunch.iconset
cp "$bin" "$app/Contents/MacOS/Hunch"
"$bin" --icon build/icon.png
for size in 16 32 128 256 512; do
  sips -z $size $size build/icon.png --out build/Hunch.iconset/icon_${size}x${size}.png >/dev/null
  sips -z $((size * 2)) $((size * 2)) build/icon.png --out build/Hunch.iconset/icon_${size}x${size}@2x.png >/dev/null
done
iconutil -c icns build/Hunch.iconset -o "$app/Contents/Resources/Hunch.icns"
cat > "$app/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>$name</string>
  <key>CFBundleIdentifier</key><string>$id</string>
  <key>CFBundleExecutable</key><string>Hunch</string>
  <key>CFBundleIconFile</key><string>Hunch</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0.1</string>
  <key>CFBundleVersion</key><string>2</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
codesign --force --sign - --identifier "$id" "$app"
if [[ "${1:-}" == "--install" || "${1:-}" == "--local" ]]; then
  # Only the copy being replaced is closed: the other Hunch keeps running.
  pkill -f "/Applications/$name.app/" 2>/dev/null && sleep 1 || true
  rm -rf "/Applications/$name.app"
  cp -R "$app" "/Applications/$name.app"
  open "/Applications/$name.app"
fi
if [[ "${1:-}" == "--dmg" ]]; then
  # A disk image with the app and a shortcut to Applications to drag it onto.
  mkdir build/dmg && cp -R "$app" build/dmg/ && ln -s /Applications build/dmg/Applications
  hdiutil create -quiet -volname Hunch -srcfolder build/dmg -ov -format UDZO build/Hunch.dmg
  rm -rf build/dmg
  echo "Built build/Hunch.dmg"
fi
echo "Built $app"
