# 12. Sign with a certificate of our own

## Status

Accepted (2027-01-02)

## Context

Tinktone will be downloaded and will update itself. macOS ties the Microphone and Accessibility
permissions to the app's identifier and the certificate that signed it, so every release has to be
signed with the same one.

Until now, `make build` signed with a free Apple Development certificate. It is meant for
development, runs out every year, and its name holds the maintainer's mail address, which anyone
could read in the app. Signed ad hoc, each build is a new app for macOS, and the permissions are
lost with every update.

The options were:

- A paid Apple Developer membership, 99 US dollars a year: Apple checks the app, and macOS opens a
  downloaded Tinktone without a warning.
- A certificate of our own: free, valid for as long as we choose, and it holds only the name
  Tinktone. macOS blocks the first start of a downloaded Tinktone until people allow it.

## Decision

We will sign Tinktone with a certificate of our own, named Tinktone and valid for 20 years. The
certificate and its key stay out of the repository; `docs/sign-tinktone.md` says how they are kept.

Others build with `TINKTONE_SIGN_IDENTITY`, ad hoc or with a certificate of theirs.

## Consequences

- The permissions stay through updates. Tried on 2027-01-02 with a small test app and the
  Microphone permission.
- Nothing in the app names a mail address.
- People who download Tinktone have to click Open Anyway in System Settings before its first start.
- If the key is lost, everyone has to allow the permissions again. If someone else gets it, they can
  sign an app that macOS takes for Tinktone. Apple can't revoke it for us.
- A certificate of our own has no Apple team, so the app can load frameworks such as an updater's
  only without macOS's library validation.
- Changing to a paid membership later is possible. People then allow the permissions once more.
