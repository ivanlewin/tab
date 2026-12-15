#!/bin/sh
# Builds build/Tab.app (release) and signs it ad-hoc.
set -e
cd "$(dirname "$0")"
swift build -c release
APP=build/Tab.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Tab "$APP/Contents/MacOS/Tab"
cp Resources/Info.plist "$APP/Contents/Info.plist"
codesign --force --sign "${SIGN_IDENTITY:--}" --identifier local.tab.Tab "$APP"
echo "Built $APP"
