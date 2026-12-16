# 4. Stream speech to the engine

## Status

Accepted (2026-12-16). Superseded by ADR-0009 (2026-12-16).

## Context

The completed clips described in ADR 3 omitted every quiet block. This cut
out parts of words and shortened pauses. Apple could only start recognition
once the detector ended the clip. The mic reports no handle events.

## Decision

We will stream 50 ms audio blocks to the on-device engine from speech onset,
including up to 250 ms of preceding audio. We will preserve quiet blocks and
replace detected tones with silence. We will count voiced samples toward the
minimum and elapsed samples from onset toward the maximum.

We will finalize after sustained quiet or the duration limit. Each dictation
has its own stream. Results are delivered in capture order, only after the
detector accepts the dictation and the engine returns final text.

## Consequences

- Recognition can run while the user speaks. Brief noises can start work
  that is then discarded.
- A pause can still end a dictation while the handle is held.
- The app in front at speech onset must still be in front at delivery.
  Switching capture or setup modes cancels outstanding work.
