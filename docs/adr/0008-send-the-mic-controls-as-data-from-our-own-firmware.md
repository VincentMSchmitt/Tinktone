# 8. Send the mic's controls as data from our own firmware

## Status

Accepted (2026-12-16). Supersedes [ADR 1](0001-detect-mic-buttons-as-audio-tones.md) and
[ADR 7](0007-turn-the-buttons-off-with-no-mode-led.md). Its data link is superseded by
[ADR-0010](0010-send-faster-with-sixteen-pitches-and-a-pitched-pilot.md) (2026-12-17).

## Context

[ADR 1](0001-detect-mic-buttons-as-audio-tones.md) gets the buttons to the Mac as tones that the
stock firmware plays into the line-out. That leaves gaps: Tinktone hears only Execute, never a
press of Mode or Slot; it guesses the handle from the sound, so dictation ends on a pause and
the handle in Settings flickers; the tones sit in the speech band; and they depend on the
firmware's pitch shift, which loses the highest mode B tone. The mic offers far more than three
buttons: two handle switches and a position sensor, a volume knob, 8 LEDs, an accelerometer.

The mic is an RP2350 with a NAU88L21 codec. CircuitPython 11 supports it, and its USB boot
loader sits in the chip's ROM, so no firmware can break it: Teenage Engineering's firmware can
always be flashed back. In use, only the 3.5 mm cable should be needed; it carries one way.

Spikes on the branch `spike/high-band-data` measured the path through the user's USB adapter:

- It passes 15–19.5 kHz, above the voice.
- A two-pitch data link at 1000 bits/s lost 2.6 % of its frames to interference bursts under a
  millisecond, whose source (codec or adapter) is open.
- At 500 bits/s with Hamming(7,4) and interleaving, 2 of 1,197 frames were lost, none of 240
  while the user talked loudly.

## Decision

We will write our own firmware for the mic in CircuitPython, kept in `firmware/` in this
repository. It replaces the stock voice effects and sound playback; it offers everything the
hardware can do, and Tinktone chooses what to use.

- The mic keeps its mode (buttons off and up to 4 modes) and slot, and shows them on its LEDs as
  the stock firmware does, plus LED extras that can be switched off.
- It sends one way over the line-out, above the voice: a pilot tone while the handle is held, and
  frames at 500 bits/s with Hamming(7,4), interleaving, a sync word and a CRC-16. They carry
  every press, Execute with its mode and slot (sent twice), the handle position, the knob, and
  its full state repeated while anything changes, so a lost frame is made good by the next one.
  It reports going to sleep and waking up, with its firmware version.
- The voice is low-passed below the data band. The knob sets the voice level only.
- Tinktone finds the data band for each adapter by calibration: over USB it has the mic play a
  sweep and measures what arrives. Until then the mic uses 15–19.5 kHz.
- USB is for setup only: a serial channel for requests and settings, which the mic keeps in its
  own memory, and the mic disk for firmware files. Tinktone installs and updates the firmware,
  and flashes the stock firmware back from a file the user downloads.
- Tinktone supports only this firmware. It stops detecting tones (ADR 1) and loading them onto
  the mic (ADR 7); a mic with the stock firmware has to be flashed first.

## Consequences

- Dictation can follow the handle exactly, and Settings can show the mic's mode, slot and
  handle as they change.
- Up to 16 actions; the highest mode B tone and mode off stop being special cases.
- The protocol has room for the accelerometer and the battery level later.
- The mic has to be flashed once by hand, with the handle fully squeezed and a button pressed.
- Tinktone reads the mic one way only, but has a firmware to maintain. The tone detector, Load
  Tones and the tone steps of the setup guide go.
- Tinktone no longer works with a mic on the stock firmware.
- The line-out loses the voice above about 7 kHz and carries a faint high tone some people hear.
- Only one adapter was measured. One that cuts the high band leaves no room for data, which is
  why calibration decides the band.
- CircuitPython kept up at 48 kHz once frame buffers were made at startup, but it is slow; the
  firmware may have to move to C.
