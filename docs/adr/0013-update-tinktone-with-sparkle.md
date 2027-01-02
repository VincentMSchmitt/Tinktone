# 13. Update Tinktone with Sparkle

## Status

Accepted (2027-01-02)

## Context

A new version of Tinktone meant getting the source and building it. People expect a Mac app to find
and install its updates itself. An updater replaces the app's code, so a mistake in it can put
someone else's code on people's Macs.

The options were:

- [Sparkle](https://sparkle-project.org), an updater many Mac apps outside the App Store use. It
  checks a signature on each update, shows the windows, replaces the app and starts it again.
- Our own: no dependency, but we would write and maintain all of that, including its security.

## Decision

We will use Sparkle 2, pinned to an exact version, as Tinktone's first dependency from outside.

- Tinktone reads the list of versions, `appcast.xml`, from the latest GitHub release, once a day and
  on Check for Updates… in the menu. Settings → General turns the daily check off. It sends nothing
  about the Mac or its use; GitHub sees what it sees with any download, such as the IP address.
- Each update is signed with Tinktone's update key. Its public half is in `packaging/Info.plist`,
  its private half only in the maintainer's keychain. Sparkle refuses anything else.
- An update that Tinktone finds by itself is announced with a notification. Only when notifications
  are off does Sparkle show its window.
- Nothing is installed without a click.
- The app is signed with the entitlement `com.apple.security.cs.disable-library-validation`. Without
  it, macOS doesn't load Sparkle, because our certificate has no Apple team (ADR 12).

## Consequences

- People update from within the app. The permissions stay, since the certificate does.
- The app may load a library that someone else signed. To use that, someone would have to change the
  app or its folder on the Mac first. With a paid Apple Developer membership, the entitlement can go.
- If the update key is lost, installed versions can't update any more, and people have to download
  Tinktone again. It needs a backup like the certificate.
- Until the first release, Check for Updates… says that it can't get the update information.
- A new version of Sparkle is taken on purpose, by changing `Package.swift`.
