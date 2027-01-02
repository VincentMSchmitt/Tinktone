# Listening status and sounds

What Tinktone shows while it listens, and when it plays a sound.

## Status menu

The status menu starts with whether Tinktone listens: a green dot while it does, a red one while
it doesn't, and what keeps it from listening. The switch next to it pauses and resumes listening. Below that is the last dictation, with a button that
copies the whole text. It is there even when it couldn't be typed, for example because another app
came to the front. If the last dictation or action didn't work, a small line says why. Tinktone
keeps the last dictation in memory only, so it is gone once you quit.

Then come Settings and finally Quit. This applies Apple's [menu bar conventions](https://developer.apple.com/design/human-interface-guidelines/the-menu-bar)
to a menu bar extra.

## Listening status

When listening is enabled, General shows the selected input, its status and Reconnect Audio.
When paused, the status row shows only a red dot and Paused. If capture stalls
for eight seconds, Tinktone attempts to reconnect once. Reconnect Audio restarts capture
manually. A disconnected device is detected again when it returns. Use
Open Settings for missing permissions.

While you dictate, the menu bar shows a moving waveform in place of the mic. With Reduce Motion on
in macOS, it stays still.

## When dictation appears

A dictation starts when you hold the handle and ends when you let go.
Tinktone transcribes on this Mac while you speak, and pauses don't end the
dictation. It keeps up to 250 ms from before you held the handle.

Tinktone ignores a dictation with less than 400 ms of speech, so a squeeze
without speaking types nothing, and it splits a dictation after 30 seconds.
Only final text is typed. If another app is in front when
the result arrives, Tinktone skips it. Pausing or reconnecting cancels
unfinished dictation.

## Dictation cleanup

Settings → Audio → Cleanup applies to the next dictation, including the preview
in the setup guide. Button actions and macros stay unchanged.

- **Natural** (default) removes common standalone hesitations such as English
  “um” and “uh” or German “äh” and “ähm”. It tidies punctuation around those
  words. In English, “Please, um, keep SwiftUI.” becomes “Please keep SwiftUI.”
  In German, “Wir starten um acht.” keeps “um”. Other languages pass through.
- **Verbatim** keeps the words and punctuation returned by Apple. Apple can
  still omit sounds or add punctuation during recognition.
- **Intelligent** starts with Natural and uses Apple Intelligence on this
  Mac to check a proposed correction or repeated phrase in English or German.
  For example, “Make the button blue, no scratch that, make it green” can
  become “Make the button green”. With “Delete the file. No, don't do that.”
  the result can be empty, so Tinktone types nothing.

Keep the correction in the same dictation, before you let go of the handle.
After that, “scratch that” cannot undo earlier typing. Intelligent can take a few
extra seconds. It skips passages with quoted examples, multiple correction
cues or more than 1,200 characters. It can miss or misinterpret a correction.
Use Verbatim when exact phrasing matters.

Intelligent requires Apple Intelligence to be enabled and its on-device
language model to be ready for the selected language. If the model is
unavailable, fails or declines the edit, Tinktone uses Natural. In that case
spoken corrections can appear literally. Tinktone never contacts a server
for cleanup.

## Alert sound

Under Audio, choose an alert sound and click the play icon to preview it.
Tink, one of the macOS system sounds, is the default. Choose None for silence. Automatic feedback plays only
after posting a nonempty dictation result to the active app. macOS does not
confirm whether the recipient accepted the simulated keystrokes. Macros,
shortcuts, blocked output, and failed recognition do not trigger this alert.
