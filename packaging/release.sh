#!/bin/bash
# Makes the files of a release in dist/release: the app to download, the signed list of versions
# that Tinktone checks (appcast.xml), and the notes. It publishes nothing: docs/release-tinktone.md
# says what to do with them.
set -euo pipefail
cd "$(dirname "$0")/.."
stop() { echo "No release: $1" >&2; exit 1; }

version="$(plutil -extract CFBundleShortVersionString raw packaging/Info.plist)"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || stop "the version in packaging/Info.plist is \"$version\", not like 0.2.0."
[ -z "$(git status --porcelain)" ] || stop "there are changes that aren't committed."
# A release that others can't rebuild from its tag would be wrong, so its commit has to be on main.
git fetch --quiet origin main
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || stop "this isn't the latest commit of main on GitHub."
[ -z "$(git ls-remote --tags origin "refs/tags/v$version")" ] || stop "version $version is released already. Raise it in packaging/Info.plist."
xcrun --find actool >/dev/null 2>&1 || stop "the icon and the symbols need Xcode."

out="dist/release"
rm -rf "$out"
mkdir -p "$out"
# The version's section of the changelog, without its heading, is the release's notes.
notes="$out/Tinktone-$version.md"
awk -v heading="## [$version]" '
  index($0, "## ") == 1 { inside = index($0, heading) == 1; next }
  inside { print }' CHANGELOG.md | sed '/./,$!d' > "$notes"
[ -s "$notes" ] || stop "CHANGELOG.md has no section \"## [$version]\"."

# Always with Tinktone's own certificate, whatever TINKTONE_SIGN_IDENTITY says.
TINKTONE_SIGN_IDENTITY=Tinktone packaging/build-swift.sh
app="dist/swift/Tinktone.app"
archive="$out/Tinktone-$version.zip"
ditto -c -k --sequesterRsrc --keepParent "$app" "$archive"

# Sparkle's tools read the update key from the keychain.
tools=".build/artifacts/sparkle/Sparkle/bin"
"$tools/generate_appcast" --account tinktone --embed-release-notes \
  --download-url-prefix "https://github.com/VincentMSchmitt/Tinktone/releases/download/v$version/" "$out"

# What people will get is checked once more: the packed app, and the signature with the key it holds.
check="$(mktemp -d)"
trap 'rm -rf "$check"' EXIT
ditto -x -k "$archive" "$check"
codesign --verify --deep --strict "$check/Tinktone.app"
public="$(plutil -extract SUPublicEDKey raw "$check/Tinktone.app/Contents/Info.plist")"
[ "$("$tools/generate_keys" --account tinktone -p)" = "$public" ] || stop "the update key in the keychain isn't the one the app expects."
signature="$(sed -n 's/.*sparkle:edSignature="\([^"]*\)".*/\1/p' "$out/appcast.xml")"
[ -n "$signature" ] || stop "appcast.xml has no signature."
"$tools/sign_update" --account tinktone --verify "$archive" "$signature"

echo
echo "Tinktone $version is ready in $out. Nothing is published yet."
echo "Next: docs/release-tinktone.md, step 4."
