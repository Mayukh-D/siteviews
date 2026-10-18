#!/usr/bin/env bash
# Builds SiteViews.app (menu bar view counter for mayukhdas.com) and installs it to ~/Applications.
set -euo pipefail
cd "$(dirname "$0")"
APP=build/SiteViews.app
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS"
cp Info.plist "$APP/Contents/"
mkdir -p "$APP/Contents/Resources" && cp Resources/SiteViews.icns "$APP/Contents/Resources/"
swiftc -O -parse-as-library Sources/*.swift -o "$APP/Contents/MacOS/SiteViews" \
  -framework SwiftUI -framework ServiceManagement
codesign --force --sign - "$APP"
mkdir -p ~/Applications
rm -rf ~/Applications/SiteViews.app && cp -R "$APP" ~/Applications/
echo "installed ~/Applications/SiteViews.app"
