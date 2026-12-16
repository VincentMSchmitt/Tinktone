# 6. Check spoken corrections on the Mac

## Status

Accepted (2026-12-16)

## Context

A speaker may retract a thought or change a name or number before finishing
a dictation. Tinktone types directly into other apps, including coding tools,
so a model inventing text or following a dictated instruction could change
the user's request. Some Macs lack an available Apple Intelligence model.

## Decision

We will add an optional Intelligent mode after Natural cleanup. For English
and German, Tinktone will propose one edit based on a correction cue or a
repeated phrase. Only the current dictation and the proposed edit go to a
fresh on-device Foundation Models session with no tools. Only an explicit
approval applies the edit. Tinktone never types the model's response.

We will retain Natural as the default and as the fallback for unavailable
models, errors and declined edits. Cancelling a dictation suppresses both
the edit and the fallback.

## Consequences

- Ordinary dictation without an edit proposal incurs no model call.
- A checked edit adds latency. The queue keeps dictations in capture order.
- Corrections can be missed or wrongly approved. The model cannot undo
  earlier typing. An accepted retraction may leave nothing to type.
- Supporting another language requires rules and examples for that language.
