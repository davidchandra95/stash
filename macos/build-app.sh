#!/bin/sh
# Builds Stash.app into macos/build. Pass --debug for a debug build.
set -eu
cd "$(dirname "$0")"
config=release
[ "${1:-}" = "--debug" ] && config=debug
./build-core.sh
swift build -c "$config" --product Stash
bin=$(swift build -c "$config" --show-bin-path)
app=build/Stash.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/Stash" "$app/Contents/MacOS/Stash"
cp -R "$bin"/*.bundle "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>Stash</string>
  <key>CFBundleIdentifier</key><string>local.upnote2.native</string>
  <key>CFBundleName</key><string>Stash Native</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>LSMinimumSystemVersion</key><string>27.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - "$app"
echo "$PWD/$app"
