# The mic's data protocol

Reference for the data that the Tinktone firmware sends over the mic's line-out, above the
voice. Why the mic sends data is recorded in [ADR 8](adr/0008-send-the-mic-controls-as-data-from-our-own-firmware.md).
The code is `firmware/protocol.py`; where this page and the code differ, the code is right.

## Signals on the line-out

All at 48 kHz, one channel.

| Signal | Frequencies | When |
|---|---|---|
| Voice | below about 7 kHz (four low-pass stages at 7 kHz) | while the handle is held, at the knob's level |
| Pilot | 18 000 Hz | while the handle is held |
| Data | 15 000 Hz for bit 0, 16 000 Hz for bit 1 | one frame for each message |

The data is 500 bits/s: 96 samples per bit, each a whole number of cycles, so the phase never
jumps between bits. The pilot and the data keep their level whatever the knob says.

## Frame

| Part | Bits |
|---|---|
| Lead-in | 4 × 1 |
| Sync word | `0010110111010100` (0x2DD4) |
| Payload | 112: the 6 message bytes and their CRC-16, coded and interleaved |

A frame is 132 bits, 264 ms. The CRC is CRC-16/CCITT-FALSE over the message, high byte first.
Each of the 8 bytes becomes two Hamming(7,4) code words, high nibble first, bits in the order
p1 p2 d1 p3 d2 d3 d4. The 16 code words are interleaved: payload bit `j × 16 + i` is bit `j` of
code word `i`. One wrong bit per code word is repaired; a burst of up to 16 neighbouring bits
touches each code word once.

## Message

| Byte | Bits | Field |
|---|---|---|
| 0 | 7–4 | kind: 0 state, 1 press, 2 release |
| 0 | 3–0 | event number, 0–15 |
| 1 | | control for press and release: 0 Mode, 1 Slot, 2 Execute; else 0 |
| 2 | 2–0 | mode: 0 mode off, 1–4 |
| 2 | 4–3 | slot − 1 (0–3 for slots 1–4) |
| 3 | 0 | Mode button down |
| 3 | 1 | Slot button down |
| 3 | 2 | Execute button down |
| 3 | 3 | handle held: squeezed, however little; 0 while it is released |
| 3 | 7–4 | unused, 0 |
| 4 | | handle position, smoothed, from 0 to 255 fully squeezed; always 0 while released |
| 5 | | knob, 0 turned fully down to 255 fully up |

Every message carries the whole state at the moment of its event, so an Execute press says
which mode and slot it was pressed in.

## When the mic sends

- Each press and release goes out twice with the same event number. Act on the first copy and
  ignore a message whose kind and event number match the one before.
- After anything changes (a press, the handle, its position, the knob), the state goes out twice
  on its own after the events.
- At most 8 messages wait. When more come, the oldest are dropped.
- While nothing changes, the mic sends no data. The handle position counts only while the handle
  is held, so the sensor's wobble at rest sends nothing.
- The handle position counts from where the handle rests, which the mic learns while the handle
  is released. Until it sees the handle squeezed further, 255 is the board file's span below that.
- Mode and Slot work whether the handle is held or released.

## Receiving

Tinktone reads the input at 48 kHz. `MicDataReceiver` in `Sources/Tinktone/MicData.swift`
waits for the lead-in, takes the exact timing from the sync word, and decodes the frame; it
measures the noise at 13 and 14 kHz every 20 ms to set how strong the data must be. It counts the
pilot as heard when it is 3 times stronger than that noise and at least a third of its usual
strength, which it learns as the pilot comes and goes. Dictation gets the input at 16 kHz,
low-passed first so the pilot and the data stay out of it.

`firmware/tests/data_fixture.py` makes the recording its tests replay from the firmware's own
code.
