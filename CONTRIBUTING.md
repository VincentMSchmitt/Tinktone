# Contributing to Tinktone

Thank you for helping! Bug reports, ideas and corrections to the
documentation are as welcome as code.

## Where to start

For a new feature or a new dependency, please open an issue first, so we
can check together whether it fits and you don't do the work for nothing.
Corrections don't need one.

Tinktone is built around the Teenage Engineering EP-2350 mic, sold as
"FX MIC" and earlier as "Ting". Support for other microphones is out of scope
for now.

## Questions and bugs

For a question, open an issue with the question form. For a bug, open an
[issue](https://github.com/VincentMSchmitt/Tinktone/issues) and say which
macOS version, input adapter and dictation language you use. I do this in my free time
and usually answer within a week.

Please [report security problems privately](https://github.com/VincentMSchmitt/Tinktone/security/advisories/new).

Everyone taking part follows the [code of conduct](https://github.com/VincentMSchmitt/.github/blob/main/CODE_OF_CONDUCT.md).
It says how to report a problem privately.

## Set up the project

You need macOS 26 or newer and Apple's command line tools
(`xcode-select --install`). Fork the repository, then run:

```sh
git clone https://github.com/YOUR-NAME/Tinktone.git
cd Tinktone
make test
```

If the tests pass, you're ready. `make build` also builds and signs the app;
`TINKTONE_SIGN_IDENTITY=- make build` signs it ad hoc.

Xcode 26 or newer is optional: `make build` uses it to compile the app icon,
`packaging/Tinktone.icon`, which you can edit in Icon Composer, and the symbols
of the menu bar and the Mic tab, `packaging/Symbols.xcassets`. Without Xcode,
the app shows the same icon as a picture, `packaging/Tinktone.icns`, without
the glass, dark and tinted looks, and Apple's microphone symbols. If you change
the icon, export the picture again too.

The tests replay recorded speech and tones. They don't cover device
routing, macOS permission prompts, live speech recognition or keystrokes in
another app, so try a change on the mic as well.

## Hand in your change

1. Create a branch from the latest `main`, named after its type and topic
   (`fix/missed-tones`), and change only one thing in it.
2. Add a test: new features and bug fixes come with Swift Testing tests in
   `Tests/TinktoneTests/`.
3. Update the docs if users notice the change, and add a line to
   `CHANGELOG.md`.
4. Run `make lint` and `make test`. Fix what they report.
5. Commit with a type, such as `fix: ignore tones during dictation`, and
   say why in the body.
6. Open a pull request: what changes and why, how you tested it, and where I
   should start. If there's an issue, add `Closes #12`. Pull requests wait
   for my review; I merge them and make the releases.

You can use AI, but please say so in the pull request. Only hand in what you
have read, understood and tested yourself.

## Documentation

- Update the docs in the same pull request as anything a user or caller notices:
  README, docs/, documentation comments, GLOSSARY.md, docs/adr/, CHANGELOG.md.
- Every page in docs/ is one Diátaxis kind: tutorial, how-to guide, reference or explanation.
- Use the terms in GLOSSARY.md; never the words listed under Avoid.
- Name the changed docs in the pull request description.

## Decisions

Important decisions are recorded in `docs/adr/` as architecture decision records (Nygard's format).

- Write one for a decision that affects the structure, qualities, dependencies, interfaces
  or build of the software. Not for a refactor or a choice that follows an existing record.
- File: `docs/adr/NNNN-short-title.md`, the next number after the highest. Never reuse a number.
- Five parts: `# N. Title`, `## Status` (`Accepted (YYYY-MM-DD)`), `## Context`, `## Decision`
  ("We will …"), `## Consequences` (good and bad). One or two pages, no front matter.
- Add it to the pull request of the code it explains. The review is the decision.
- Never delete a record or change its Context, Decision or Consequences after merging.
  A changed decision gets a new record ("Supersedes ADR-NNNN"); the old record's Status
  becomes "Superseded by ADR-NNNN (date)". One that no longer applies becomes "Deprecated (date)".
- Read the records on the area you change first. If your change goes against one, say so
  in the pull request.

## Who decides

Tinktone is maintained by one person, @VincentMSchmitt, who makes the final
decision on issues and pull requests and explains it there.

Maintainers are invited after several months of contributions and reviews.
There is no fixed number, and asking for the role doesn't speed it up.

If Tinktone is no longer maintained, the README will say so and the
repository will be archived. You are welcome to fork it.
