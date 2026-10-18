#!/usr/bin/env bash
# Builds SiteViews.app and zips it for a GitHub release. Ad-hoc signed, not notarized.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${1:-1.0}"
APP=build/SiteViews.app
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" dist
cp Info.plist "$APP/Contents/"
mkdir -p "$APP/Contents/Resources" && cp Resources/SiteViews.icns "$APP/Contents/Resources/"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
swiftc -O -parse-as-library Sources/*.swift -o "$APP/Contents/MacOS/SiteViews" \
  -framework SwiftUI -framework ServiceManagement
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"
rm -f "dist/SiteViews-$VERSION.zip"
ditto -c -k --keepParent "$APP" "dist/SiteViews-$VERSION.zip"
shasum -a 256 "dist/SiteViews-$VERSION.zip" | tee "dist/SiteViews-$VERSION.zip.sha256"
