#!/bin/bash
# Builds the driver, tisctl and mldevices into ./build. The way the app is assembled comes from KoukeNeko/Project-Key
# tools/fair-eval/mac/build.sh @ fedaa5ce. MIT, see LICENSE-Project-Key.txt.
set -euo pipefail
cd "$(dirname "$0")"
app=build/imedrive.app
rm -rf build && mkdir -p $app/Contents/MacOS
swiftc -O -target "$(uname -m)-apple-macos14.0" driver/KeyPlan.swift driver/main.swift -o $app/Contents/MacOS/imedrive
cp driver/Info.plist $app/Contents/Info.plist
codesign --force -s - $app
swiftc -O tools/tisctl.swift -o build/tisctl
swiftc -O tools/mldevices.swift -o build/mldevices
