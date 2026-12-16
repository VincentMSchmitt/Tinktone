# 3. Use Apple SpeechAnalyzer for on-device dictation

## Status

Accepted (2026-12-16)

## Context

Tinktone needs to turn speech into dictation entirely on the Mac. External
commands could send audio elsewhere and required users to install and configure
other programs. Apple's SpeechAnalyzer is available starting with macOS 26.
The mic already supplies 16 kHz mono samples that SpeechTranscriber can use.

## Decision

We will require macOS 26 and use SpeechAnalyzer with SpeechTranscriber as the
only engine. The engine receives a completed clip in memory and returns text.
The controller retains responsibility for clip order, setup previews and
checking the destination before typing.

We will offer installed speech languages only. If the selected language is
missing, dictation stops until a suitable language is available. Tinktone
will never request a download or fall back to a server.

## Consequences

- Users need a Mac that supports SpeechTranscriber and installed speech assets.
  Older macOS releases and external engine commands are no longer supported.
- The app needs no extra transcription package or temporary audio file.
- A future on-device engine can implement the same interface without changing
  how Tinktone detects tones or types dictation.
