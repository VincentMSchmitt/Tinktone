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
- Speech recognition with Apple Speech on this Mac, MacWhisper, whisper.cpp,
  openai-whisper or a custom command.
- A list of apps that never receive dictation or keystrokes.
- A setup guide on first launch that walks you through connecting the mic,
  the permissions, the tones, a button test and a first dictation. Settings
  → General can show it again.

### Changed

- **Breaking:** Tinktone replaces TINK Agent. Settings now live in
  `~/.tinktone/config.json`: move your old `~/.tink-agent/config.json`
  there, and grant Microphone, Accessibility and Speech Recognition again.

### Fixed

- The app now really runs on macOS 14 and later. Earlier builds needed the
  macOS version they were built on.
- Each Settings tab is now as tall as its content, and the window resizes
  when you switch tabs or a tab's content changes. General was far too tall
  before.
- Settings opens on the tab you used last.
