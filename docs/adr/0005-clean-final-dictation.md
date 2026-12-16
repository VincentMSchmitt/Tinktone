# 5. Clean final dictation on the Mac

## Status

Accepted (2026-12-16)

## Context

SpeechTranscriber can include hesitations in its final text. A sound that
marks a hesitation in one language can be an ordinary word in another.
For example, German uses “um” to introduce a time. Technical dictation
can also contain intentional repetition, literal strings and negation.

## Decision

We will apply a local text filter after the engine returns final text and
before the queue delivers it to setup or the active app. Each dictation
keeps the language and cleanup mode selected when it began.

Natural is the default. It targets a small set of English and German
hesitations. Verbatim retains Apple's wording. Neither mode interprets
spoken instructions to edit previous words.

## Consequences

- The filter works independently of the speech engine and requires no
  additional software, language model or network access.
- Some hesitations remain. An isolated word that looks like a hesitation
  can also be intentional. Users can choose Verbatim for literal wording.
- Macros and button actions bypass cleanup.
