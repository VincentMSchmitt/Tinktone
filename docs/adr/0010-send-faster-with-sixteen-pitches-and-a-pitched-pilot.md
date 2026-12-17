# 10. Send faster with sixteen pitches and a pitched pilot

## Status

Accepted (2026-12-17). Supersedes the data link of
[ADR 8](0008-send-the-mic-controls-as-data-from-our-own-firmware.md): its 500 bits/s on two
pitches and the pilot's fixed pitch.

## Context

With ADR 8's link, the drawing in Settings lags the mic. A frame takes 264 ms on the line, so
every message is at least that old when it arrives, and the handle position can change only
about four times a second. Each event goes out twice, and a press, its release and their copies
hold the line for more than a second, so a second press of Mode waits about 1.1 s. The Mac adds
at most 21 ms.

Shorter steps aren't the way out: at 1000 bits/s, bursts of interference under a millisecond
broke 2.6 % of the frames (ADR 8). The spike on the branch `spike/faster-link` kept the 2 ms
step and measured, on the user's USB adapter with the handle released:

- Every pitch from 8 to 19.5 kHz arrives 45 to 58 dB above the noise.
- In 30 minutes, about 3,900 frames each: 16 pitches per step (4 bits, 72 ms a frame) lost
  none, as reliable as the two-pitch link (2 lost).
- A pilot moving between 31 pitches from 18 to 19.5 kHz was read exactly in 99.76 % of 20 ms
  blocks. The wrong readings came in blocks where it arrived weak, mostly at a change of pitch.

Not measured: the voice with the handle held, and a real squeeze.

## Decision

We will send each frame as 2 ms steps of one of 16 pitches, and let the pilot's pitch say the
handle position.

- A step is 96 samples at one of 16 pitches from 9 to 16.5 kHz, 500 Hz apart, each a whole
  number of cycles. It carries 4 bits, Gray-coded so a neighbouring pitch costs one bit.
- A frame is 8 sync steps, then the same 6-byte message and CRC-16 as before, as Hamming(7,4)
  code words, interleaved so the 4 bits of a step belong to 4 code words: 36 steps, 72 ms.
- The pilot plays while the handle is held, as before, at one of 31 pitches from 18 to
  19.5 kHz, 50 Hz apart: 18 kHz for a held handle just squeezed, 19.5 kHz fully squeezed. The
  Mac reads it every 20 ms, for whether the handle is held and how far.
- The handle position no longer causes a message. Messages still carry it.
- A new event's first copy goes out before older copies and repeated states.
- The firmware smooths the handle position over time, not over loop rounds.

## Consequences

- A message takes 72 ms on the line instead of 264 ms, and the handle position arrives every
  20 ms instead of with a message, so the drawing can follow the mic closely.
- A second press no longer waits behind the copies of the first.
- The handle position has 31 steps instead of 256.
- The data reaches down to 9 kHz, closer to the voice's 7 kHz low-pass, and whether loud speech
  disturbs it is unmeasured. Moving the data up again would cost speed.
- The mic briefly falters when the pilot changes pitch; a reading can be wrong for one 20 ms
  block.
- The firmware and Tinktone have to be updated together: neither understands the old link.
