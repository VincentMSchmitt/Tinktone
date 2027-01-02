# Release Tinktone

How the maintainer releases a new version. You need Xcode, and the certificate and the update key in
your login keychain ([Sign Tinktone for a release](sign-tinktone.md)).

1. Choose the version, in [semantic versioning](https://semver.org/). Open a pull request that
   - sets `CFBundleShortVersionString` in `packaging/Info.plist`, the only place with the version;
   - renames `## [Unreleased]` in `CHANGELOG.md` to the version and the date, such as
     `## [0.2.0] - 2027-02-01`, and adds a new, empty `## [Unreleased]` above it. People read this
     section in the update window, so leave out what they don't notice.
2. Merge it and get the latest `main`.
3. Run `make release`. It tests, builds and signs Tinktone and writes three files to `dist/release`.
   It publishes nothing, and stops if something is missing.
   macOS may ask whether `generate_appcast` may use the update key: type your Mac's password and
   click **Always Allow**.

   | File | What it is |
   |---|---|
   | `Tinktone-0.2.0.zip` | The app to download |
   | `appcast.xml` | The signed list of versions that Tinktone checks |
   | `Tinktone-0.2.0.md` | The notes, from the changelog |

4. Unpack the `.zip`, open that Tinktone and try a dictation.
5. On GitHub, [draft a new release](https://github.com/VincentMSchmitt/Tinktone/releases/new):
   - Create the tag `v` and the version, such as `v0.2.0`, on `main`.
   - Paste the notes.
   - Attach the `.zip` and `appcast.xml`, without renaming them.
   - Leave **Set as the latest release** on and **Set as a pre-release** off. Tinktone reads
     `appcast.xml` from the latest release only.
6. Publish it, then choose **Check for Updates…** in an older Tinktone: it should offer the new one.

If a release turns out broken, release a higher version with the fix. Tinktone never goes back to a
lower one.
