#!/bin/sh
# Builds build/Tab.app (release) and signs it.
# Uses the local identity from scripts/make-signing-cert.sh so macOS permissions survive rebuilds.
set -e
cd "$(dirname "$0")"
ROOT="$(pwd)"
swift build -c release
APP=build/Tab.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Tab "$APP/Contents/MacOS/Tab"
cp Resources/Info.plist "$APP/Contents/Info.plist"

KC="$ROOT/.signing/tab-signing.keychain-db"
[ -f "$KC" ] || ./scripts/make-signing-cert.sh
security unlock-keychain -p tab-signing "$KC"
HASH="$(security find-certificate -c "Tab Local Signing" -Z "$KC" | awk '/SHA-1/ {print $3}')"
codesign --force --keychain "$KC" --sign "$HASH" --identifier local.tab.Tab "$APP"
echo "Built $APP"
