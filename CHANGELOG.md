# Changelog

All notable changes to Tinktone are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/), and the project uses
[Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- A native macOS menu bar app that types your dictation into the app in
  front while you hold the mic's handle.
- Eight button slots in two modes, each sending a key, a key combination or
  a text macro when the mic plays its tone.
- Load tones puts the tone files on the mic and backs up the files it
  replaces.
- On-device dictation with Apple SpeechAnalyzer using installed languages.
- Settings → Audio → Cleanup offers Natural (the default) for common English
  and German hesitations and Verbatim to keep Apple's wording.
- Optional Intelligent cleanup uses on-device Apple Intelligence to check
  spoken corrections and repetitions in English and German. If unavailable,
  it uses Natural.
- A list of apps that never receive dictation or keystrokes.
- A setup guide on first launch that walks you through connecting the mic,
  the permissions, the tones, a button test and a first dictation. Settings
  → General can show it again.
- The setup guide checks the mic’s firmware when you load the tones. Below
  1.1.2 the mic plays its factory sounds instead of the tones, so the guide
  asks you to update and links to the download.
- The first Tinktone firmware for the mic, in `firmware/`. It sends every press,
  the handle and the knob as data above the voice on the line-out. Tinktone
  doesn't read that data yet, so keep the stock firmware on the mic for now.

### Changed

- Tinktone reads the mic's input at 48 kHz instead of 16 kHz, so it can hear
  the data of the Tinktone firmware. With that firmware on the mic, the
  drawing in Settings → Buttons follows the mic live: its mode and slot LEDs,
  the buttons while they are down, and how far the handle is squeezed.
- The mic with no mode LED lit is now called mode off, in Settings → Buttons,
  the setup guide and the docs. Before, Tinktone said its buttons were off.
- **Breaking:** Load the tones again. Each press of the mic's Mode button
  now switches between mode A (1st or 3rd mode LED) and mode B (2nd or 4th).
  With no mode LED lit, the mic is in mode off: Tinktone sends nothing, and
  dictation works as usual. The tone files are new; old files on the mic
  make mode A and B sound wrong.
- Settings → Buttons listens to the mic while it is in front: press Execute
  and it selects the mode and slot the mic played, and lights Execute, and
  Mode or Slot when they changed. With no mode LED it says the mic is in
  mode off. While you hold the handle, the drawing's handle lies against the
  mic, here and in the setup guide. It replaces Test Button in
  Settings → Privacy.

- Tinktone transcribes as you speak and types only the final text. It
  retains quiet syllables and pauses and silences detected button tones.

- **Breaking:** Requires macOS 26 or newer and SpeechTranscriber support.
  The previous Apple recognizer and external engines have been removed.
  Old engine settings are ignored. Select a language in Settings → Audio.

- **Breaking:** Tinktone replaces TINK Agent. Settings now live in
  `~/.tinktone/config.json`: move your old `~/.tink-agent/config.json`
  there, and grant Microphone and Accessibility again.

### Fixed

- The mic in Settings → Buttons fills its LEDs from the top like the mic:
  the top mode LED for mode A, the top two for mode B, and every slot LED up
  to the selected slot. Before, it showed no LED for mode A, the 1st for
  mode B, and one slot LED. The setup guide's button step now also shows no mode LED
  in mode off.

- A quiet button tone no longer fires its slot twice. When the tone's level
  dipped for a moment, Tinktone counted the rest of it as a second press
  and could let the quiet part into the dictation.

- Load Tones shows in Settings → Privacy whether the tones were copied, or
  why not. Before, the result appeared only in the menu bar status.

- Load Tones recognizes the EP-2350 over USB even when its disk is named
  FX MIC DISK. The four WAV files now go to the disk root, matching
  the paths in the mic’s configuration.

- Each Settings tab is now as tall as its content, and the window resizes
  when you switch tabs or a tab's content changes. General was far too tall
  before.
- Settings opens on the tab you used last.
