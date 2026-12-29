#!/usr/bin/env bash
# Build HonestEQ.app from the Swift Package.
# Usage:  ./build.sh          # release build, universal binary
#         ./build.sh debug    # debug build (faster iteration)

set -euo pipefail

CONFIG="${1:-release}"
PRODUCT="HonestEQ"
APP_BUNDLE="build/${PRODUCT}.app"

echo "==> Building HonestEQ ($CONFIG, native arch)..."
# Native architecture only. Universal (fat arm64+x86_64) requires the full
# Xcode app (XCBuild), which most users don't have — Command Line Tools alone
# handle single-arch builds cleanly.  For personal use, single-arch = fine.
# --build-system native: the default (swiftbuild) engine stamps the binary's
# SDK version as the deployment target (14.0) instead of the real SDK. macOS
# then draws the app's controls in its legacy style, with wider text-field
# padding that clips the 40 pt band fields ("4.32" shows as "4.3").
# ponytail: the flag is deprecated. When SwiftPM removes it, restamp instead:
#   vtool -set-build-version macos 14.0 <sdk> -replace -output X X
if [ "$CONFIG" = "release" ]; then
    swift build -c release --build-system native
    BIN_PATH=".build/release/${PRODUCT}"
else
    swift build --build-system native
    BIN_PATH=".build/debug/${PRODUCT}"
fi

echo "==> Assembling .app bundle at $APP_BUNDLE ..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/${PRODUCT}"
cp Info.plist "$APP_BUNDLE/Contents/Info.plist"
# One version for the whole project: the VERSION file at the top of the repo.
# It is written into the bundle here; macOS (Finder, About) and the app's own
# code (ProfileKeys.appVersion) read it from the bundle.
VERSION="$(tr -d '[:space:]' < ../VERSION)"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP_BUNDLE/Contents/Info.plist"

# App icon: compile the Icon Composer file into the bundle. This writes
# Assets.car (the layered icon macOS 26 and later draw) and HonestEQ.icns
# (the flat icon older macOS uses). Info.plist names both.
echo "==> Compiling app icon..."
# Full paths: actool does not resolve "../" from this folder.
ICON="$(cd ../assets && pwd)/HonestEQ.icon"
xcrun actool "$ICON" \
    --compile "$PWD/$APP_BUNDLE/Contents/Resources" \
    --app-icon HonestEQ --platform macosx --minimum-deployment-target 14.0 \
    --output-partial-info-plist "$PWD/.build/icon-info.plist" > /dev/null
test -f "$APP_BUNDLE/Contents/Resources/Assets.car" || { echo "App icon was not compiled." >&2; exit 1; }

echo "==> Ad-hoc signing..."
codesign --force --deep --sign - "$APP_BUNDLE"

echo ""
echo "Built $APP_BUNDLE"
echo "Run with:  open $APP_BUNDLE"
echo "Or double-click it in Finder."
