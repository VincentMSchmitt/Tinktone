# The mic's data protocol

Reference for the data that the Tinktone firmware sends over the mic's line-out, above the
voice. Why the mic sends data is recorded in [ADR 8](adr/0008-send-the-mic-controls-as-data-from-our-own-firmware.md),
and why it sends it this way in [ADR 10](adr/0010-send-faster-with-sixteen-pitches-and-a-pitched-pilot.md).
The code is `firmware/protocol.py`; where this page and the code differ, the code is right.

## Signals on the line-out

All at 48 kHz, one channel.

| Signal | Frequencies | When |
|---|---|---|
| Voice | below about 7 kHz (four low-pass stages at 7 kHz) | while the handle is held, at the knob's level |
| Data | 16 pitches from 9 000 to 16 500 Hz, 500 Hz apart | one frame for each message |
| Pilot | 31 pitches from 18 000 to 19 500 Hz, 50 Hz apart | while the handle is held |

The data is sent in steps of 2 ms (96 samples), each at one of the 16 pitches, a whole number of
cycles, so the phase never jumps between steps. Pitch `k` is 9 000 + 500 × `k` Hz. The pilot and
the data keep their level whatever the knob says.

The pilot's pitch says the handle position: 18 000 Hz just held, 19 500 Hz fully squeezed. Pitch
`p` (0–30) is 18 000 + 50 × `p` Hz, for a handle position of `p` × 255 / 30. Each pitch is a
looped 20 ms sound, a whole number of cycles. When the pitch changes, the new sound starts from
its beginning, so for one 20 ms block the pilot can read weak or wrong.

## Frame

| Part | Steps |
|---|---|
| Sync | 8: pitches 0, 9, 3, 14, 6, 11, 1, 12 |
| Payload | 28: the 6 message bytes and their CRC-16, coded and interleaved, 4 bits a step |

A frame is 36 steps, 72 ms. The CRC is CRC-16/CCITT-FALSE over the message, high byte first.
Each of the 8 bytes becomes two Hamming(7,4) code words, high nibble first, bits in the order
p1 p2 d1 p3 d2 d3 d4. The 16 code words are interleaved: payload bit `j × 16 + i` is bit `j` of
code word `i`. Payload step `s` carries payload bits 4`s` to 4`s` + 3, first bit highest, as a
value `v` sent at pitch `v` XOR (`v` >> 1) (Gray code), so a neighbouring pitch costs one bit.
One wrong bit per code word is repaired: any one wrong step, and up to four neighbouring wrong
steps (8 ms), are repaired.

## Message

| Byte | Bits | Field |
|---|---|---|
| 0 | 7–4 | kind: 0 state, 1 press, 2 release, 3 sleep, 4 wake |
| 0 | 3–0 | event number, 0–15 |
| 1 | | control for press and release: 0 Mode, 1 Slot, 2 Execute. Protocol version for sleep and wake, now 4 (see below). 0 for state |
| 2 | 2–0 | mode, 1–4. Firmware before 0.3.1 also sends 0, with no mode LED lit; Execute then does nothing |
| 2 | 4–3 | slot − 1 (0–3 for slots 1–4) |
| 3 | 0 | Mode button down |
| 3 | 1 | Slot button down |
| 3 | 2 | Execute button down |
| 3 | 3 | handle held: squeezed, however little; 0 while it is released |
| 3 | 7–4 | unused, 0 |
| 4 | | handle position when the message was sent, smoothed, from 0 to 255 fully squeezed; always 0 while released. The pilot's pitch is newer |
| 5 | | knob, 0 turned fully down to 255 fully up |

Every message carries the whole state at the moment of its event, so an Execute press says
which mode and slot it was pressed in.

## When the mic sends

- Each event (a press, a release, sleep and wake) goes out twice with the same event number. The copy waits until every
  newer event has gone out once, so a quick second press isn't held up. Act on the first copy
  and ignore an event whose number was among the last 8 events.
- After anything changes (a press, the handle being held or released, the knob), the state goes
  out twice on its own after the events. Moving a held handle sends nothing: the pilot's pitch
  says where it is.
- At most 8 messages wait. When more come, the oldest copies are dropped, then the oldest events.
- While nothing changes, the mic sends no data.
- When the mic switches on, it sends wake as its first event, and counts its events from 1 again.
- Unused for its sleep time (5 minutes, unless Tinktone set another over the
  [settings port](mic-settings.md)), the mic sends sleep and then switches itself off. A press, a release and
  the knob are uses, and so is every moment the handle is held, a button is down or a computer is
  connected over USB. If the mic still has power a second later, it holds the power again and
  sends wake.
- The handle position is smoothed over time: a change shows by two thirds after about 25 ms,
  however fast the firmware's loop runs. The pilot moves to the next pitch only once the position
  is well past the current one, so a handle between two pitches doesn't make it flicker.
- The handle position counts from where the handle rests, which the mic learns while the handle
  is released. Until it sees the handle squeezed further, 255 is the board file's span below that.
- Mode and Slot work whether the handle is held or released.

## Versions

The firmware has two version numbers:

- The **protocol version** says which messages and settings requests the firmware understands.
  It is a counter that rises only when they change, and goes in byte 1 of sleep and wake and in
  the answer to `hello` on the [settings port](mic-settings.md). 1 was the first firmware; 2
  added the settings port; 3 added the requests for firmware updates; 4 added the LED
  animations.
- The **firmware version** says which firmware it is, in semantic versioning, such as 0.1.0. It
  goes only in the answer to `hello`.

Both are in `firmware/protocol.py`.

## Receiving

Tinktone reads the input at 48 kHz. `MicDataReceiver` in `Sources/Tinktone/MicData.swift`
measures every data pitch over the last 2 ms, every 4 samples. A frame has ended where at least 6
of its 8 sync steps have the right pitch as the strongest; the exact timing is where the sync steps
stand out most, and each payload step is its strongest pitch. Every 20 ms it measures the noise
between the data and the pilot, at 17 250 and 17 500 Hz, to set how strong the data must be, and
reads the strongest pilot pitch. It counts the pilot as heard when it is 3 times stronger than that
noise and at least a third of its usual strength, which it learns as the pilot comes and goes, and
takes the handle position from its pitch. A wake makes it forget the events it remembers, since
the mic counts them from the start again; the same wake within 2 s is its copy. Dictation gets
the input at 16 kHz,
low-passed first so the pilot and the data stay out of it.

`firmware/tests/data_fixture.py` makes the recording its tests replay from the firmware's own
code.
