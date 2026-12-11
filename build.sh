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
codesign --force --sign - "$APP" >/dev/null 2>&1 || true

echo "Built $PWD/$APP"
