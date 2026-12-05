#!/bin/bash
# Builds WildTick and wraps it into a double-clickable Mac app: build/WildTick.app,
# then copies it into /Applications (skip that with: ./scripts/build-app.sh --no-install)
# (Without full Xcode, Swift only produces a bare program; a ".app" is just a
#  folder with that program plus an Info.plist describing it.)
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release

APP=build/WildTick.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/WildTick "$APP/Contents/MacOS/WildTick"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"   # made by scripts/build-icon.sh

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>             <string>WildTick</string>
    <key>CFBundleDisplayName</key>      <string>WildTick</string>
    <key>CFBundleIdentifier</key>       <string>io.github.wildtick</string>
    <key>CFBundleExecutable</key>       <string>WildTick</string>
    <key>CFBundlePackageType</key>      <string>APPL</string>
    <key>CFBundleIconFile</key>         <string>AppIcon</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>CFBundleVersion</key>          <string>1</string>
    <key>LSMinimumSystemVersion</key>   <string>14.0</string>
    <key>NSHighResolutionCapable</key>  <true/>
</dict>
</plist>
PLIST

# "Ad-hoc" signature: lets macOS run it locally without a paid developer account.
codesign --force --sign - "$APP" >/dev/null 2>&1 || true
echo "Built $APP"

# Install: replace the copy in /Applications, so Launchpad/Dock always open the latest.
# (Quits WildTick first if it's running; your sightings live in ~/Library, not in the app.)
if [[ "${1:-}" != "--no-install" ]]; then
    pkill -x WildTick 2>/dev/null && sleep 1 || true
    rm -rf /Applications/WildTick.app
    ditto "$APP" /Applications/WildTick.app
    echo "Installed /Applications/WildTick.app"
fi
