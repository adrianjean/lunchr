#!/bin/zsh
# ./build.sh            build build/Lunchr.app
# ./build.sh install    build, copy to /Applications, (re)start
# Set by release.sh: LUNCHR_UNIVERSAL=1 (arm64 + x86_64), LUNCHR_IDENTITY (signing identity),
# LUNCHR_VERSION (e.g. 1.0.1; the build number is the commit count).
set -euo pipefail
cd "${0:a:h}"

arch=()
[[ "${LUNCHR_UNIVERSAL:-}" == 1 ]] && arch=(--arch arm64 --arch x86_64)
swift build -c release $arch
bin="$(swift build -c release $arch --show-bin-path)/Lunchr"
app=build/Lunchr.app

rm -rf "$app"    # overwriting a running, signed binary gets it killed
mkdir -p "$app/Contents/MacOS"
cp "$bin" "$app/Contents/MacOS/Lunchr"
cp Info.plist "$app/Contents/Info.plist"
if [[ -n "${LUNCHR_VERSION:-}" ]]; then
  plutil -replace CFBundleShortVersionString -string "$LUNCHR_VERSION" "$app/Contents/Info.plist"
  plutil -replace CFBundleVersion -string "$(git rev-list --count HEAD)" "$app/Contents/Info.plist"
fi

# Layered icon for macOS 26+, .icns for older. actool comes with Xcode, not the command line tools.
mkdir -p "$app/Contents/Resources"
if xcrun --find actool >/dev/null 2>&1; then
  xcrun actool Icon/Lunchr.icon --compile "$app/Contents/Resources" --app-icon Lunchr \
    --platform macosx --target-device mac --minimum-deployment-target 14.0 \
    --output-partial-info-plist .build/icon.plist --errors --warnings >/dev/null
else
  echo "No Xcode: building without the app icon"
fi

cp PrivacyInfo.xcprivacy "$app/Contents/Resources/"

# Sandboxed like the App Store build. Settings live in ~/Library/Containers/ca.axonz.lunchr.
identity="${LUNCHR_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Apple Development|Developer ID/ {print $2; exit}')}"
# Releases need a secure timestamp (it asks Apple's server, so local builds skip it).
stamp=(); [[ -n "${LUNCHR_IDENTITY:-}" ]] && stamp=(--timestamp)
codesign --force --options runtime $stamp --entitlements Lunchr.entitlements --sign "${identity:--}" "$app"
echo "Built $app"

if [[ "${1:-}" == install ]]; then
  pkill -x Lunchr || true
  ditto "$app" /Applications/Lunchr.app
  open /Applications/Lunchr.app
  echo "Installed /Applications/Lunchr.app"
fi
