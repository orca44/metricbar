#!/bin/zsh
# Builds MetricBar.app into ./build
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release

APP=build/MetricBar.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/MetricBar "$APP/Contents/MacOS/MetricBar"
cp Info.plist "$APP/Contents/Info.plist"
mkdir -p "$APP/Contents/Resources"
[[ -f Resources/AppIcon.icns ]] || swift Scripts/make-icon.swift
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Ad-hoc signed by default: fine on the Mac that built it, but Gatekeeper blocks a downloaded copy.
# To sign for distribution: SIGN_IDENTITY="Developer ID Application: Name (TEAMID)" ./build.sh
if [[ -n "${SIGN_IDENTITY:-}" ]]; then
    codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
else
    codesign --force --options runtime --sign - "$APP"
fi

echo "Built $PWD/$APP"
