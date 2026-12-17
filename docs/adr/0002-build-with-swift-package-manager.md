# 2. Build with Swift Package Manager

## Status

Accepted (2026-12-14)

## Context

Tinktone was built by calling `swiftc` directly. The build script and the
Makefile each listed the source files to compile, the tests were a custom
runner of preconditions in `NativeTests/main.swift`, and the tests found
their recorded fixtures by a path relative to the working directory.

The project is built with Apple's Command Line Tools alone; Xcode is not
installed. Swift Testing comes with the Command Line Tools; XCTest does not.

The options were:

- An Xcode project: needs Xcode, which isn't installed, and its generated
  `project.pbxproj` is hard to read and diff in a review.
- Keep the bare `swiftc` calls: no standard test framework, and the file
  lists live in a script that has to be kept in step with the sources.
- A Swift package: works with the Command Line Tools, gives the code the
  standard `Sources/` and `Tests/` layout, runs Swift Testing with
  `swift test`, and Xcode can open the package later if it is installed.

## Decision

We will build Tinktone as a Swift package: one executable target
`Tinktone` in `Sources/Tinktone/` and one test target `TinktoneTests` in
`Tests/TinktoneTests/`, written with Swift Testing, with its fixtures
declared as test resources. A library target `MicImage` and an executable
target `MakeMicImage`, which the build runs, write the `.uf2` that sets up
a mic (ADR 8); the tests import the library.

We will keep the bundle inputs (`Info.plist`, the icon and the
entitlements) in `packaging/`, and `packaging/build-swift.sh` will run the
tests, build the release binary with `swift build`, wrap it into the
app bundle and put the `.uf2` there.

## Consequences

- `swift build` and `swift test` work without Xcode, and SwiftPM finds the
  sources itself; no script lists files any more.
- Each test has a name and reports the values it compared, and one failing
  test no longer stops the others.
- SwiftPM cannot make an `.app`, so the script still assembles and signs
  the bundle around the binary.
- With the Command Line Tools, `swift test` sometimes fails to find Swift
  Testing's macro plugin. `make test` passes the plugin folder to the
  compiler, so the tests are run with `make test` rather than bare
  `swift test`.
- The package keeps the Swift 5 language mode, which the code was compiled
  with before. Moving to Swift 6 and its strict concurrency checks is a
  separate change.
- The tests import the executable target with `@testable import`. A later
  split into a `TinktoneCore` library target, imported by both the app and
  the tests, is possible.
