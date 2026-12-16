# Listening status and sounds

What Tinktone shows while it listens, and when it plays a sound.

## Status menu

The status menu groups listening status and the primary command, followed
by Settings and finally Quit. This applies Apple's [menu bar conventions](https://developer.apple.com/design/human-interface-guidelines/the-menu-bar)
to a menu bar extra.

## Listening status

When listening is enabled, General shows the selected input, its status and Reconnect Audio.
When paused, the status row shows only a red dot and Paused. If capture stalls
for eight seconds, Tinktone attempts to reconnect once. Reconnect Audio restarts capture
manually. A disconnected device is detected again when it returns. Use
Open Settings for missing permissions. The menu bar shows the last activity.

## When dictation appears

Tinktone starts transcribing on this Mac while you speak. It keeps up to
250 ms before speech starts to catch quiet beginnings. Short pauses stay
in the audio. Detected button tones are replaced with silence.

The handle sends no release signal. By default, 800 ms of quiet ends a
dictation, even if you are still holding the handle. Tinktone ignores
bursts with less than 400 ms of speech and splits long dictation after
30 seconds. Only final text is typed. If another app is in front when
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

Keep the correction in the same dictation. If you pause long enough to end
it, “scratch that” cannot undo earlier typing. Intelligent can take a few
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
