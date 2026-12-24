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
  <key>NSMicrophoneUsageDescription</key><string>Record speech for on-device dictation in your note.</string>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
xcrun actool --compile "$PWD/$app/Contents/Resources" --platform macosx \
  --minimum-deployment-target 27.0 --app-icon Stash \
  --output-partial-info-plist "$PWD/build/icon.plist" "$PWD/Stash.icon"
/usr/libexec/PlistBuddy -c 'Merge build/icon.plist' "$app/Contents/Info.plist"
# A consistent development identity lets Keychain recognize subsequent builds.
# Distribution certificates are only used when explicitly selected on this Mac.
identity=${STASH_CODESIGN_IDENTITY:-}
if [ -z "$identity" ] && [ -f build/signing-identity ]; then
  identity=$(cat build/signing-identity)
fi
if [ -z "$identity" ]; then
  identity=$(security find-identity -v -p codesigning | awk '
    /"(Apple Development|Mac Developer):/ { count++; id=$2 }
    END { if (count == 1) print id }')
fi
if [ -z "$identity" ]; then
  echo "No unique development identity. Using ad hoc signing. Set STASH_CODESIGN_IDENTITY to choose a certificate." >&2
  identity=-
fi
codesign --force --timestamp=none --sign "$identity" "$app"
codesign --verify --strict "$app"
echo "$PWD/$app"
