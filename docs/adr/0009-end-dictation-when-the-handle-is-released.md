# 9. End dictation when the handle is released

## Status

Accepted (2026-12-16). Supersedes [ADR 4](0004-stream-speech-to-the-engine.md).

## Context

ADR 4 streams each dictation to the engine and ends it after 800 ms of quiet, because the mic
reported no handle events. A pause to think ended a dictation while the handle was still held,
and a held handle with nothing said could still start one from a noise.

With the Tinktone firmware ([ADR 8](0008-send-the-mic-controls-as-data-from-our-own-firmware.md))
the mic plays a pilot while the handle is held, and Tinktone hears it within 20 ms.

## Decision

We will start a dictation when the handle is held and end it when it is released, whatever is
said or not said in between.

- As in ADR 4, we will stream 50 ms blocks to the on-device engine from the start, with up to
  250 ms of audio before it, and keep quiet blocks. Each dictation has its own stream, and
  results are delivered in capture order once the engine returns final text.
- The handle counts as released after 100 ms without the pilot, so one missed block doesn't
  split a dictation.
- A dictation with less than 400 ms of voiced audio is discarded, so a squeeze without speech
  types nothing.
- A dictation is split after 30 seconds; while the handle stays held, the next one starts at
  once.

## Consequences

- Pauses no longer end a dictation; letting go of the handle does, so the text arrives as soon
  as the engine finishes.
- Without the pilot there is no dictation at all: with the stock firmware, or with an adapter
  that cuts the band the pilot is in.
- Squeezing the handle without speaking opens a stream that is then discarded.
- The app in front when the handle is held must still be in front at delivery, as before.
