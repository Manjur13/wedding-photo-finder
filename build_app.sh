#!/bin/bash
# Builds "Wedding Photo Finder.app" into this folder.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release

APP="Wedding Photo Finder.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/PhotoFinder "$APP/Contents/MacOS/PhotoFinder"
cp -R Models/FaceNet.mlpackage "$APP/Contents/Resources/"
cp Assets/AppIcon.icns "$APP/Contents/Resources/"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>PhotoFinder</string>
    <key>CFBundleIdentifier</key><string>local.photofinder.app</string>
    <key>CFBundleName</key><string>Wedding Photo Finder</string>
    <key>CFBundleDisplayName</key><string>Wedding Photo Finder</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.photography</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSRemovableVolumesUsageDescription</key><string>Reads your wedding photos from the pendrive to find people in them.</string>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$APP"
echo "Built: $(pwd)/$APP"
