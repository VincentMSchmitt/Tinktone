# 7. Turn the buttons off with no mode LED

## Status

Accepted (2026-12-16). Superseded by ADR-0008 (2026-12-16).

## Context

[ADR 1](0001-detect-mic-buttons-as-audio-tones.md) builds mode A and mode B
from two presets on the orange mode button. On firmware 1.1.2 the mode button
has five positions: "no effect" (no mode LED) and four preset slots (mode LEDs
1–4), which `config.json` fills with presets `pos` 0–3.

With "no effect" the mic plays the tone files unchanged; no preset applies,
so no `config.json` setting can change or silence that position. With mode A
recorded in the files, no mode LED and the 1st LED both played mode A. Five
positions can't alternate between two modes, so one mode always came twice in
a row. A preset at `pos` 4 is not supported: it made the 4th LED play only a
click and left the mic confused until a restart.

People want each press of the mode button to switch modes, and a position
where the buttons do nothing while dictation goes on.

## Decision

We will put tone files on the mic that sit three semitones below mode A
(1261, 1934, 2607 and 3279 Hz) and let the presets raise them: pitch +3 for
mode A on mode LEDs 1 and 3, pitch +13.5 for mode B on mode LEDs 2 and 4.
Mode A and mode B keep their frequencies.

We will detect the four unchanged tones too, as "buttons off": they fire no
action and are kept out of the dictation like every other tone. The button
test shows them as Buttons off.

## Consequences

- Each press of the mode button between LED 1 and 4 switches between mode A
  and mode B. With no mode LED the buttons are off and dictation works.
- Mode A and B keep their frequencies, so tone settings and the detection of
  the eight slots stay as they were.
- The detector listens for twelve tones. The closest pair, 2607 Hz (buttons
  off) and 2751 Hz (mode B, slot 1), is 144 Hz apart.
- The lowest tone, 1261 Hz, is nearer the speech band than 1500 Hz. The
  tonality gate from ADR 1 keeps speech from firing it, as the recorded speech
  fixture shows.
- Mics that have the old tone files play mode A and B at the wrong pitch, so
  everyone has to load the tones again.
- The tones depend on the firmware applying the preset pitch exactly; on
  1.1.2 mode B came within 5 Hz.
