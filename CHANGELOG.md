# Changelog

All notable changes to Tinktone are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/), and the project uses
[Semantic Versioning](https://semver.org/).

## [Unreleased]

## [1.0.0] - 2027-01-02

The first release. Tinktone turns Teenage Engineering's FX MIC (EP-2350, earlier sold as "Ting") into
a voice and button controller for your Mac.

### Dictation

- Hold the handle, talk and let go: Tinktone types what you said into the app in front.
- Speech is turned into text on your Mac, with Apple's speech recognition. Your voice never leaves it.
- Many languages: download more from Apple with Manage Languages… and remove them again.
- Cleanup leaves out fillers such as "um" in English and German. If you like, Apple Intelligence also
  applies corrections you say out loud.
- The menu keeps your last dictation ready to copy, even when it couldn't be typed.
- Choose apps that never receive dictation or keystrokes.

### Buttons

- Sixteen slots in four modes, each with a key, a key combination or a text of your choice. Execute
  sends the one you selected.
- Settings → Mic shows the mic live: its LEDs, its buttons and how far you squeeze the handle.

### The mic

- Tinktone needs its own firmware on the mic, which replaces the voice effects and sounds. Tinktone
  installs it for you, and can put Teenage Engineering's firmware back from a file you download.
- New firmware installs with one click over USB. If that fails, the old one is put back.
- The mic switches itself off when you don't use it, after 1 minute to 1 hour.
- Twelve LED animations for switching on and off.

### The app

- A setup guide takes you from connecting the mic to your first dictation.
- Tinktone finds its own updates and installs them when you click.

### Good to know

- You need macOS 27 or newer, a Mac with Apple silicon, and a USB audio adapter for the mic's
  line-out. Tinktone was tested with one adapter so far; with another, the buttons may be less
  reliable.
- macOS blocks the first start, because Apple hasn't checked Tinktone. The
  [README](https://github.com/VincentMSchmitt/Tinktone#install) says how to open it.
