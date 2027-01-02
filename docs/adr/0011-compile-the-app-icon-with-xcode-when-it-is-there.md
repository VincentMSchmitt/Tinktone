# 11. Compile the app icon with Xcode when it is there

## Status

Accepted (2027-01-02)

## Context

The app icon shows the FX MIC, drawn in Apple's Icon Composer, so macOS can give it glass, a dark
and a tinted look. The menu bar and the Mic tab show it too, as SF Symbols of our own. Both have to
be compiled into `Assets.car` by `actool`, which comes only with Xcode. Tinktone is built with the Command Line Tools alone (ADR 2), and contributors
shouldn't have to install Xcode for an icon.

The options were:

- Require Xcode for `make build`: one way to build, but a large download for everyone.
- Commit the compiled `Assets.car`: no Xcode needed, but a binary that nobody can review and that
  can fall behind the drawing.
- Compile it when `actool` is there, and show a plain picture of the same icon when it isn't.

## Decision

We will keep the icon's source in `packaging/Tinktone.icon` and the symbols' in
`packaging/Symbols.xcassets`, and compile them in `packaging/build-swift.sh` when `xcrun` finds
`actool`. Without it, the build goes on, says so, and the app shows `packaging/Tinktone.icns`, the
same icon as a picture, and Apple's microphone symbols (`Sources/Tinktone/MicSymbol.swift`).

## Consequences

- `make build` still works with the Command Line Tools alone.
- An app built without Xcode has no glass, dark and tinted looks and no symbols of the FX MIC.
  Releases have to be built with Xcode selected.
- `Tinktone.icns` has to be exported again by hand when the drawing changes.
