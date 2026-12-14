#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export MACOSX_DEPLOYMENT_TARGET=14.0
app="dist/swift/Tinktone.app"
contents="$app/Contents"
mkdir -p build "$contents/MacOS" "$contents/Resources"
swiftc Native/{Signal,Capture,Output,Shortcut,InputGain,Feedback}.swift NativeTests/main.swift -o build/native-test
build/native-test
swiftc -O Native/*.swift -o "$contents/MacOS/Tinktone"
cp Native/Info.plist "$contents/"
cp -R ting-config LICENSE "$contents/Resources/"
cp Native/Tinktone.icns "$contents/Resources/"
codesign --force --options runtime --sign "${TINKTONE_SIGN_IDENTITY:-Apple Development}" --entitlements packaging/Tinktone.entitlements "$app"
codesign --verify --strict --verbose "$app"
