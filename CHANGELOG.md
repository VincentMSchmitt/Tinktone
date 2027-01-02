# Changelog

All notable changes to Tinktone are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/), and the project uses
[Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- A native macOS menu bar app that types your dictation into the app in
  front while you hold the mic's handle.
- Sixteen button slots in four modes, each sending a key, a key combination
  or a text macro when you press Execute on the mic.
- An app icon that shows the FX MIC, with a light, a dark and a tinted look. The menu bar and
  Settings → Mic show it as a symbol, slashed while listening is paused.
- On-device dictation with Apple SpeechAnalyzer. Manage Languages… in the language menu
  downloads more speech languages from Apple, one at a time, and removes those again.
- Settings → Audio → Cleanup offers Natural (the default) for common English
  and German hesitations and Verbatim to keep Apple's wording.
- Optional Intelligent cleanup uses on-device Apple Intelligence to check
  spoken corrections and repetitions in English and German. If unavailable,
  it uses Natural.
- A list of apps that never receive dictation or keystrokes.
- A setup guide on first launch that walks you through connecting the mic,
  the permissions, a button test and a first dictation. Settings → General
  can show it again.
- Settings → Hardware updates the mic's firmware when the mic's USB cable is plugged in and its
  firmware is older than Tinktone's. Tinktone puts the mic's old files back if the update
  fails. A notification says when new firmware is ready, and when an update
  failed while Settings wasn't open.
- Settings → Hardware → Restore flashes the Tinktone firmware again through the mic's boot drive, or
  Teenage Engineering's firmware from a file. Nothing is saved on the Mac; earlier builds kept
  backups in `~/Library/Application Support/Tinktone/Mic backup`, which you can delete.
- Firmware 0.2.1: the mic pauses and restarts its code for Tinktone's firmware updates, and
  after a new `boot.py` runs a band of light through its LEDs, the mode LEDs from the top and
  then the slot LEDs, and switches off. The Adafruit
  libraries it needs are now in `firmware/lib/`. To update from 0.1.1, plug in the mic's USB
  cable and click Update to 0.3.1 in Settings → Hardware.
- Firmware 0.3.0: the mic plays an LED animation when it goes to sleep and when you switch it on.
  Settings → Hardware picks each from twelve animations or None, and plays
  the one under the pointer on a drawing of the mic. Pressing a button or squeezing the handle while the mic switches off to sleep keeps it on.
- The app carries `Tinktone.uf2`: CircuitPython 11.0.0 and the mic's firmware in one file, so
  one flash through the mic's boot drive sets up a mic (`firmware/README.md`).
- Settings → Hardware sets up a mic on Teenage Engineering's firmware: Install Tinktone
  Firmware… shows how to reach the boot drive and flashes the mic once it appears.
- The setup guide asks for the mic's USB-C cable, and Connect the Mic waits, without Skip,
  until the adapter is there and the mic shows over that cable. Its button test offers to
  install the Tinktone firmware on a mic with Teenage Engineering's firmware. Without data from the mic
  or its cable, the test asks for the cable instead of waiting for the firmware.
- Notifications: the setup guide asks macOS to allow them, Settings →
  General turns them off, and Settings → Privacy shows whether macOS allows
  them. Clicking a notification opens the Settings tab it is about.
- Tinktone's own firmware for the mic, in `firmware/`. It sends every press,
  the handle and the knob as data above the voice on the line-out, and
  Tinktone reads it.
- The mic switches itself off after 5 minutes without use, so its batteries
  last, and stays on while a computer is connected over USB. Settings →
  Mic shows when the mic is asleep.
- Settings → Hardware shows the mic's firmware version and sets how long the mic
  stays on unused before it switches off, from 1 minute to 1 hour, while
  its USB cable is plugged in. The mic keeps the setting itself.
- Firmware 0.1.0: the mic opens a settings port over USB, keeps its
  settings through a power-off, and names its disk TINKTONE. Copy the new
  `boot.py` and `settings.py` onto the mic as `firmware/README.md` says,
  then switch the mic off and on.
- Firmware 0.1.1: the mic no longer offers USB MIDI and a USB keyboard and
  mouse, which Tinktone doesn't use. Copy the new `boot.py` and
  `protocol.py` onto the mic, then switch it off and on.

### Changed

- Tinktone finds its own updates with Sparkle, once a day and with Check for Updates… in the menu,
  says so in a notification, and installs one when you click. Settings → General turns the daily
  check off.
- Tinktone is signed with a certificate of its own, so the permissions stay when it is updated. After
  this change, macOS asks for Microphone and Accessibility once more.
- Firmware 0.3.1: after mode 4, the Mode button goes back to mode 1, so a mode is always selected
  and at least one mode LED is lit. Before, a step with no mode LED came between them, where
  Execute sent nothing. To stop shortcuts, use the switch in Tinktone's menu.
- The status bar menu starts with the app icon, whether Tinktone listens, a switch that pauses
  it, and the last dictation with a button that copies it. The input's name is in Settings → Audio.
- The waveform in the menu bar moves while you dictate.
- The Settings tabs are Mic, Audio, Hardware, Privacy and General. Mic was Buttons, and Hardware
  was Mic. The window title is the tab's name.
- **Breaking:** Tinktone works only with the Tinktone firmware on the mic.
  It no longer hears the stock firmware's tones, and Load Tones and the
  tone step of the setup guide are gone. Put the firmware on the mic as
  `firmware/README.md` says. Your shortcuts for mode A and B are now modes 1
  and 2.
- Tinktone reads the mic's input at 48 kHz instead of 16 kHz, so it hears the
  firmware's data.
- Settings → Mic listens to the mic while it is in front: the drawing
  follows the mic live, with its mode and slot LEDs, the buttons while they
  are down and how far the handle is squeezed, and Execute selects the mode
  and slot it was pressed in. It replaces Test Button in Settings → Privacy.

- Tinktone transcribes as you speak and types only the final text. It
  retains quiet syllables and pauses.
- A dictation follows the handle: it starts when you hold the handle and
  ends when you let go. Pauses no longer end it.

- **Breaking:** Requires macOS 26 or newer and SpeechTranscriber support.
  The previous Apple recognizer and external engines have been removed.
  Old engine settings are ignored. Select a language in Settings → Audio.

- **Breaking:** Tinktone replaces TINK Agent. Settings now live in
  `~/.tinktone/config.json`: move your old `~/.tink-agent/config.json`
  there, and grant Microphone and Accessibility again.

### Fixed

- The mic in Settings → Mic fills its LEDs from the top like the mic.
  Before, it showed one mode LED and one slot LED.

- Each Settings tab is now as tall as its content, and the window resizes
  when you switch tabs or a tab's content changes. General was far too tall
  before.
- Settings opens on the tab you used last.
- The setup guide's level check passes with speech at the middle of the meter. Before, every
  short gap between words started its one-second count again, so only loud speech passed.
- Tinktone uses much less of the processor while it listens. Before, every new input level rebuilt
  the Settings window, 20 times a second and even while it was closed.
- With macOS keyboard navigation on, the focus ring in the setup guide's last step fits the
  Finish button. Before, it stuck out to the right.
- Firmware 0.2.3: dictation works after the mic saved a setting. Before, the mic could send
  noise instead of the voice until it restarted, and Tinktone said "Nothing to type".
- Firmware 0.2.2: a setting saved right after the mic sent a message no longer damages that
  message. The mic now waits until the message is out.
- After the mic's USB-C cable is unplugged, Settings → Hardware no longer says the mic runs
  Teenage Engineering's firmware. Before, Tinktone kept the mic disk it had seen last.
- A firmware update or restore that doesn't fit on the mic disk no longer
  starts. Before, the copy ran out of space and could leave the mic with
  damaged files. Settings → Hardware now says how much space is missing.
- When a firmware update fails partway, Tinktone puts back only the files
  that changed, and a file it can't put back no longer stops the others.
  Before, it wrote every file again and gave up at the first one it
  couldn't write.
