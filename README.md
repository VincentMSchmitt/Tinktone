# Tinktone

Tinktone turns a Teenage Engineering EP-2350 mic, sold as "FX MIC" and earlier
as "Ting", into a voice and button controller for AI coding agents such as Claude Code and Codex.

Hold the handle, talk, let go, and the dictation is typed into the app in
front. Tinktone's own firmware for the mic sends every button press as data
above your voice on the line-out, and Tinktone turns Execute into a keystroke
or a text macro: Enter to approve, Escape to reject, Control-C to interrupt,
up to sixteen slots in four modes. It is a native macOS menu bar app written
in Swift.

Tinktone is a personal side project in early development (0.x). It started
as a fork of [tink-agent](https://github.com/tajchert/tink-agent) by Michal
Tajchert, a Python implementation of the same idea, and is now a rewrite in
Swift.

## Install

You need macOS 26 or newer on a Mac with Apple silicon and SpeechTranscriber support, the mic with
the Tinktone firmware, and a USB audio adapter for its line-out.
[firmware/README.md](firmware/README.md) says how to put the firmware on the mic.

1. Download `Tinktone-….zip` from the
   [latest release](https://github.com/VincentMSchmitt/Tinktone/releases/latest), unpack it and move
   Tinktone to your Applications folder. It can't update itself from the Downloads folder.
2. Open it. Apple hasn't checked Tinktone, because that takes a paid membership, so macOS blocks the
   first start. Close the warning.
3. Open System Settings → Privacy & Security, scroll down to Security and click **Open Anyway** next
   to Tinktone. The button is there for about an hour after you tried to open it. Confirm with your
   password.

Do this only with a Tinktone from this page. After that, Tinktone opens normally and finds its own
updates.

### Build it yourself

You also need Apple's command line tools (`xcode-select --install`).

```sh
git clone https://github.com/VincentMSchmitt/Tinktone.git
cd Tinktone
TINKTONE_SIGN_IDENTITY=- make build
cp -R dist/swift/Tinktone.app ~/Applications/
open ~/Applications/Tinktone.app
```

`make build` runs the tests, then builds and signs `dist/swift/Tinktone.app`
for this Mac's architecture. `TINKTONE_SIGN_IDENTITY=-` signs it ad hoc, and
macOS asks for the permissions again after each rebuild. To keep them, name a
code signing certificate of yours instead, such as
`TINKTONE_SIGN_IDENTITY="Apple Development"`. Builds are not notarized.

Apple SpeechAnalyzer transcribes on this Mac as you speak. Tinktone types
the final text when you let go of the handle. See [when dictation appears](docs/listening-status-and-sounds.md#when-dictation-appears).
If the mic is asleep, fully squeeze the handle and wait until its LEDs light up before you speak.
Select a language in Settings → Audio, or add one there with Manage Languages… in the menu: Tinktone then asks macOS to download that
language from Apple. It downloads nothing else, and never sends audio to a server. To find updates,
it asks GitHub once a day for the latest version; Settings → General turns that off. Older engine
settings in `~/.tinktone/config.json` are ignored. Your saved language,
shortcuts and excluded apps are preserved.

## Usage

In Settings → Audio → Cleanup, choose **Natural** (the default) to remove
common English and German hesitations. **Verbatim** keeps Apple's wording.
**Intelligent** uses Apple Intelligence on this Mac to check spoken corrections
within the current dictation. It falls back to Natural if unavailable. See [dictation cleanup](docs/listening-status-and-sounds.md#dictation-cleanup).

A small FX MIC appears in the menu bar. [First use](docs/first-use.md) walks
you from the permissions to the first dictation and button press.

- [Assign shortcuts](docs/assign-shortcuts.md) to the sixteen slots.
- [Listening status and sounds](docs/listening-status-and-sounds.md) lists
  what the status row, the menu and the alert sounds mean.
- [The mic](docs/mic.md) describes the hardware, and
  [the mic's settings port](docs/mic-settings.md) how Tinktone changes its settings over USB.

Version numbers cover the settings file `~/.tinktone/config.json` and the
Tinktone firmware's data. A change that makes an existing settings file or
the firmware on a mic stop working is a breaking change.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT](LICENSE) © 2026 Michal Tajchert, 2026 Vincent Schmitt
