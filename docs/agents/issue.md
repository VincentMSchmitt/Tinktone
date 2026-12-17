# Issue layout

The sections of an issue's description, in this order. A sub-issue uses `docs/agents/sub-issue.md`.
Write in plain sentences and the words of `GLOSSARY.md`. Set the issue's type: Bug, Feature or Task.

## Description

No heading: the issue starts with it.

- What is seen or missing today, with dates, versions and numbers where they're known. Write only
  what was seen, and say what is unknown.
- What done looks like, from the user's side.
- Decisions already made, and where they're recorded (an ADR, a doc). Name the files, commands and
  related issues that help whoever picks it up.
- Open questions, one line each.

## Acceptance criteria

- [ ] What must be true when it's done, one checkbox each, each one checkable.

An issue has either acceptance criteria or sub-issues, never both. An issue too big for one agent
gets sub-issues instead; until it's split, it has no criteria and says so.
