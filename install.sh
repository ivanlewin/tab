#!/bin/sh
# Builds Tab, puts it in /Applications, and starts it.
set -e
cd "$(dirname "$0")"
./build.sh
pkill -x Tab 2>/dev/null && sleep 0.5 || true
rm -rf /Applications/Tab.app
cp -R build/Tab.app /Applications/Tab.app
open /Applications/Tab.app
echo "Installed /Applications/Tab.app"
