#!/bin/bash
# Builds RigBar.app into ./build. Pass --install to copy it to /Applications.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release

APP=build/RigBar.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/RigBar "$APP/Contents/MacOS/RigBar"
cp Assets/RigBar.icns "$APP/Contents/Resources/"
# Device art is made from product photos that aren't in the repo (see README).
# The app still runs without it, just without the device pictures.
for f in mouse-base.png mouse-glow.png keyboard-glow.png keyboard-photo.png; do
    if [[ -f "Assets/$f" ]]; then cp "Assets/$f" "$APP/Contents/Resources/"
    else echo "note: Assets/$f missing; building without it" >&2; fi
done

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>RigBar</string>
    <key>CFBundleIdentifier</key><string>local.rigbar.RigBar</string>
    <key>CFBundleName</key><string>RigBar</string>
    <key>CFBundleDisplayName</key><string>RigBar</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleIconFile</key><string>RigBar</string>
    <key>CFBundleShortVersionString</key><string>0.4</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>26.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHumanReadableCopyright</key><string>Personal build</string>
</dict>
</plist>
PLIST

# Sign with the local "RigBar Local Signing" certificate (login keychain) so
# macOS ties Input Monitoring / Accessibility to the certificate, not to one
# build, and permissions survive rebuilds. Falls back to an ad-hoc signature.
IDENTITY="RigBar Local Signing"
if security find-certificate -c "$IDENTITY" >/dev/null 2>&1; then
    codesign --force --sign "$IDENTITY" --identifier local.rigbar.RigBar "$APP"
else
    echo "warning: '$IDENTITY' certificate not found; using ad-hoc signing (permissions reset on each build)" >&2
    codesign --force --sign - "$APP"
fi
echo "Built $APP"

if [[ "${1:-}" == "--install" ]]; then
    osascript -e 'tell application id "local.rigbar.RigBar" to quit' >/dev/null 2>&1 || true
    sleep 1
    rm -rf /Applications/RigBar.app
    ditto "$APP" /Applications/RigBar.app
    echo "Installed /Applications/RigBar.app"
fi
