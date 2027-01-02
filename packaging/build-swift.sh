#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="dist/swift/Tinktone.app"
contents="$app/Contents"
# macOS ties the Microphone and Accessibility permissions to the certificate, so releases are
# always signed with the same one (ADR 12).
identity="${TINKTONE_SIGN_IDENTITY:-Tinktone}"
if [ "$identity" = Tinktone ] && ! security find-identity -p codesigning | grep '"Tinktone"' >/dev/null; then
  echo "The certificate \"Tinktone\" isn't in your keychain. Sign ad hoc with"
  echo "TINKTONE_SIGN_IDENTITY=- make build, or name a certificate of yours in its place."
  exit 1
fi
make test
# SwiftPM links with the deployment target as the SDK version, which
# makes AppKit keep the look of the deployment target. Record the real SDK instead.
sdk="$(xcrun --sdk macosx --show-sdk-version)"
release=(-c release -Xlinker -platform_version -Xlinker macos -Xlinker 27.0 -Xlinker "$sdk")
swift build "${release[@]}"
bin="$(swift build "${release[@]}" --show-bin-path)"
# Start from an empty bundle, so files left out of the app don't linger from an earlier build.
rm -rf "$app"
mkdir -p "$contents/MacOS" "$contents/Resources" "$contents/Frameworks"
cp "$bin/Tinktone" "$contents/MacOS/Tinktone"
cp packaging/Info.plist "$contents/"
# The version is set once, in packaging/Info.plist. Sparkle compares this one.
version="$(plutil -extract CFBundleShortVersionString raw packaging/Info.plist)"
plutil -insert CFBundleVersion -string "$version" "$contents/Info.plist"
cp LICENSE "$contents/Resources/"
cp packaging/Tinktone.icns "$contents/Resources/"
# The icon with its glass, dark and tinted looks, drawn in Icon Composer, and our own SF Symbols.
# Their compiler, actool, comes only with Xcode. Without it, the app shows Tinktone.icns, the same
# icon as a picture, and Apple's microphone symbols.
if xcrun --find actool >/dev/null 2>&1; then
  icon="$(mktemp -d)"
  trap 'rm -rf "$icon"' EXIT
  xcrun actool packaging/Tinktone.icon packaging/Symbols.xcassets --compile "$icon" --app-icon Tinktone \
    --output-partial-info-plist "$icon/Info.plist" --platform macosx --target-device mac \
    --minimum-deployment-target 27.0 --errors --warnings --output-format human-readable-text
  cp "$icon/Assets.car" "$contents/Resources/"
else
  echo "actool not found (it comes with Xcode): the icon has no glass, dark and tinted"
  echo "looks, and the menu bar shows Apple's microphone."
fi
# The firmware Tinktone puts on the mic (ADR 8): the modules next to code.py and lib/, the same
# files FirmwareSet reads. -X leaves out extended attributes, which codesign refuses in a bundle.
mkdir -p "$contents/Resources/Firmware"
cp -X firmware/*.py "$contents/Resources/Firmware/"
cp -RX firmware/lib "$contents/Resources/Firmware/"
find "$contents/Resources/Firmware" \( -name __pycache__ -o -name '*.pyc' \) -prune -exec rm -rf {} +
# The .uf2 that sets up a mic in one flash: CircuitPython, then a mic disk named TINKTONE that
# already holds those files.
"$bin/MakeMicImage" \
  firmware/circuitpython/adafruit-circuitpython-teenage_engineering_ep2350-en_US-11.0.0.uf2 \
  "$contents/Resources/Firmware" "$contents/Resources/Tinktone.uf2"
# Sparkle installs Tinktone's updates. Its XPC services are only for sandboxed apps. codesign wants
# the inner parts signed before the outer ones.
sparkle="$contents/Frameworks/Sparkle.framework"
ditto "$bin/Sparkle.framework" "$sparkle"
rm -rf "$sparkle/XPCServices" "$sparkle/Versions/B/XPCServices"
cp .build/checkouts/Sparkle/LICENSE "$contents/Resources/Sparkle-LICENSE"
# Sparkle joins two sentences with a dash: "… is now available—you have 0.1.0." Two sentences read
# better. Only the texts change, not the keys Sparkle finds them by.
words="$sparkle/Versions/B/Resources/Base.lproj/Sparkle.strings"
plutil -convert xml1 "$words"
sed -i '' '/<string>/s/—you have/. You have/' "$words"
grep -q '<string>.*is now available\. You have' "$words" || { echo "Sparkle's texts changed: check $words"; exit 1; }
plutil -convert binary1 "$words"
for part in "$sparkle/Versions/B/Autoupdate" "$sparkle/Versions/B/Updater.app" "$sparkle"; do
  codesign --force --options runtime --sign "$identity" "$part"
done
codesign --force --options runtime --sign "$identity" --entitlements packaging/Tinktone.entitlements "$app"
codesign --verify --deep --strict --verbose "$app"
