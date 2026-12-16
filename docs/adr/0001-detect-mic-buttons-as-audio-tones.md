# 1. Detect mic buttons as audio tones

## Status

Accepted (2026-06-27). Taken over from tink-agent, where the idea was first
built and tested.

Superseded by ADR-0008 (2026-12-16).

## Context

The Ting's buttons have no data link to the Mac. Its USB-C port carries only
power and the TINGDISK file storage; the buttons and the handle send no HID,
MIDI or keyboard events. The only signal that reaches the Mac is the analog
line-out, through a USB audio adapter, and it carries the voice.

The mic can play up to four samples (`1.wav` to `4.wav`): the green button
selects one, the white button plays it, and the playback is mixed into the
line-out with the voice.

The options were:

- Read button state over USB: not possible, the port has no data channel
  for it.
- A second input device, such as a keyboard or foot pedal: works, but the
  point of the project is to drive the agent from the mic alone.
- Use the orange button's voice effect as a signal: it changes the voice,
  but is much harder to detect reliably than a clean tone.
- Put a distinct pure tone in each sample slot and detect it in the audio.

## Decision

We will load four pure tones onto the mic (1500, 2300, 3100 and 3900 Hz)
and detect them in the same 16 kHz capture as the voice, with a Goertzel
filter over 50 ms blocks. A detected tone fires the action of its slot.

We will ship a `config.json` with two explicit presets that play the samples
at fixed pitch, because the factory preset bends the sample pitch with the
handle and pushes the tones into the speech band. The first plays them as
recorded (mode A); the second, selected with the orange button, plays them
10.5 semitones higher (2751, 4218, 5685 and 7153 Hz, mode B), which gives
four more slots from the same four files.

We will accept a tone only when its bin holds a large share of the block's
total energy (`tone_tonality_min`, default 0.5), because comparing only the
four tone bins let broadband speech near 1500 Hz fire slot 1.

## Consequences

- Voice and buttons share one audio input, so one adapter is enough and
  nothing has to be installed on the mic beyond the tone files.
- The tones are audible in the line-out. Detection has to ignore speech and
  the transcription has to ignore tones; the tonality gate and the fixed
  pitch preset exist for that.
- The mic has to be prepared once: the tone files go onto TINGDISK and the
  mic is restarted. Tinktone's Load tones does this and backs up the files
  it replaces.
- The mic holds four samples, so eight actions need the second preset, and
  the user has to know which mode the orange button is in.
- Mode B's highest tone, 7153 Hz, is close to the 8 kHz limit of the 16 kHz
  capture.
- Samples play only while the mic is awake; with the handle fully released
  the mic is silent and no button works.
