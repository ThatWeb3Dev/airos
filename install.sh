#!/bin/bash
# Builds AirOS on this Mac and puts it in the Applications folder. Works with Xcode or with
# Apple's free command line tools alone. Safe to run again.
set -u
cd "$(dirname "$0")" || exit 1
stop() { printf '\nStopped: %s\n' "$1"; exit 1; }
DEST="${AIROS_DEST:-/Applications}"; [ -w "$DEST" ] || [ -n "${AIROS_DEST:-}" ] || DEST="$HOME/Applications"
mkdir -p "$DEST" build

[ "$(uname -s)" = Darwin ] || stop "AirOS needs a Mac."
[ "$(sw_vers -productVersion | cut -d. -f1)" -ge 14 ] || stop "AirOS needs macOS 14 or later."
if ! xcrun --find swiftc >/dev/null 2>&1; then
  xcode-select --install 2>/dev/null
  stop "Click Install in the window that opened. When it has finished, run this again."
fi

APP=build/AirOS.app; rm -rf "$APP"
# If this Mac cannot compile AirOS, the ready-built copy that comes with the download is used.
failed() {
  grep -E "error:" build/log.txt | sort -u | head -5
  [ -f prebuilt/AirOS-app.zip ] || stop "The build failed. The full log is $PWD/build/log.txt"
  echo "The build failed (log: $PWD/build/log.txt). Installing the ready-built copy instead."
  rm -rf "$APP"; ditto -x -k prebuilt/AirOS-app.zip build || stop "The ready-built copy could not be unpacked."
}
XCODE=$(xcodebuild -version 2>/dev/null | awk '/^Xcode/ {split($2, v, "."); print v[1]}')
if [ -z "${AIROS_NO_XCODE:-}" ] && [ "${XCODE:-0}" -ge 16 ]; then
  echo "Building with Xcode $XCODE. This takes about a minute."
  xcodebuild -project AirOS.xcodeproj -scheme AirOS -configuration Release -derivedDataPath build/xcode -destination 'generic/platform=macOS' ONLY_ACTIVE_ARCH=NO ARCHS="$(uname -m)" build > build/log.txt 2>&1 \
    && ditto build/xcode/Build/Products/Release/AirOS.app "$APP" || failed
else
  echo "Building with the command line tools. This takes about a minute."
  mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
  find AirOS -name '*.swift' > build/files.txt
  if xcrun swiftc -O -whole-module-optimization -parse-as-library -swift-version 5 -module-name AirOS -target "$(uname -m)-apple-macos14.0" \
    -o "$APP/Contents/MacOS/AirOS" $(cat build/files.txt) > build/log.txt 2>&1; then
    sed -e 's/$(EXECUTABLE_NAME)/AirOS/; s/$(PRODUCT_BUNDLE_IDENTIFIER)/com.airos.app/; s/$(MARKETING_VERSION)/1.2/; s/$(CURRENT_PROJECT_VERSION)/1/; s/$(MACOSX_DEPLOYMENT_TARGET)/14.0/' AirOS/Resources/Info.plist > "$APP/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIcon" "$APP/Contents/Info.plist"
    rm -rf build/AppIcon.iconset; mkdir build/AppIcon.iconset; cp AirOS/Resources/Assets.xcassets/AppIcon.appiconset/*.png build/AppIcon.iconset/
    iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns" || stop "The icon could not be made."
    codesign --force --options runtime --entitlements AirOS/Resources/AirOS.entitlements --sign - "$APP" 2>> build/log.txt || stop "The app could not be signed."
  else failed; fi
fi
codesign --verify "$APP" || stop "The app's signature is not valid."

pkill -x AirOS 2>/dev/null && sleep 1
pkill -9 -x AirOS 2>/dev/null      # in case it has stopped responding
rm -rf "$DEST/AirOS.app"
ditto "$APP" "$DEST/AirOS.app" || stop "AirOS could not be copied to $DEST."
# A new build counts as a new app for macOS, so an old Accessibility entry would look switched on without working.
[ -n "${AIROS_NO_OPEN:-}" ] || tccutil reset Accessibility com.airos.app >/dev/null 2>&1
echo; echo "AirOS 1.2 is installed in $DEST."
[ -n "${AIROS_NO_OPEN:-}" ] || open "$DEST/AirOS.app"
