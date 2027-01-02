# 3. Use Apple SpeechAnalyzer for on-device dictation

## Status

Accepted (2026-12-16)

## Context

Tinktone needs to turn speech into dictation entirely on the Mac. External
commands could send audio elsewhere and required users to install and configure
other programs. Apple's SpeechAnalyzer is available starting with macOS 26.
The mic already supplies 16 kHz mono samples that SpeechTranscriber can use.

## Decision

We will require macOS 27 and use SpeechAnalyzer with SpeechTranscriber as the
only engine. SpeechAnalyzer is there from macOS 26 on, but Tinktone was only
ever run on macOS 27. The engine receives a completed clip in memory and returns text.
The controller retains responsibility for clip order, setup previews and
checking the destination before typing.

We will offer the speech languages on this Mac, and let people add any other
that SpeechTranscriber supports. Tinktone asks macOS to download a language
only when someone picks it, and never falls back to a server. If the selected
language is missing, dictation stops until it is added or another is chosen.

Manage Languages… in the language menu adds and removes them. It removes only a language that Tinktone added.

## Consequences

- Users need a Mac that supports SpeechTranscriber and installed speech assets.
  Older macOS releases and external engine commands are no longer supported.
- macOS keeps the languages, shares them between apps and updates them. Removing
  one only tells macOS that Tinktone no longer needs it; macOS deletes it later,
  and not while something else uses it. Its folder is protected, so nobody can
  delete a language there by hand.
- macOS limits how many added languages an app can keep: 5 on the Mac this was
  built on.
- The app needs no extra transcription package or temporary audio file.
- A future on-device engine can implement the same interface without changing
  how Tinktone detects tones or types dictation.
