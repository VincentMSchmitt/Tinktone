# Build a feedback loop for a bug

How to get a fast, repeatable signal for a Tinktone bug before guessing at its cause. For
agents. Written after diagnosing the drawing's delay (2026-12-17).

## Choose the loop by where the bug lives

| Where | Loop | Time |
| --- | --- | --- |
| The firmware's logic (`firmware/mic.py`) | `make test-firmware`, or one test in `firmware/tests/test_mic.py` | under 1 s |
| The decoder and the app's reaction to messages | a Swift test replaying `Tests/TinktoneTests/Fixtures/mic-data.wav` | about 10 s |
| Timing between the mic and the drawing | a throwaway simulation running the real `mic.py` | under 1 s |
| What a pin or sensor reads | a short read over the serial console, with the user's consent | minutes |

Run one Swift suite with the same plugin path as `make test`:

```sh
P="$(swift -print-target-info | sed -n 's/.*"runtimeResourcePath": "\(.*\)".*/\1/p')/host/plugins/testing"
swift test -Xswiftc -plugin-path -Xswiftc "$P" --filter MicDataTests
```

Plain `swift build --build-tests` can fail with "plugin for module 'TestingMacros' not found".

## The recorded fixture

`python3 firmware/tests/data_fixture.py` rewrites `mic-data.wav` and `mic-data.json` from the
firmware's own code: what the mic sends for a few presses, with noise and interference.
`mic-data.json` lists when each message starts. If `mic.py` changes how messages look,
regenerate the fixture and check `git status`.

To time the decoder, feed the fixture to `MicDataReceiver` in chunks of 1,024 samples (one
capture buffer) and compare when each message is decoded with its start in `mic-data.json`.
On 2026-12-17, with ADR 8's link, every message came out 265 to 285 ms after its start: the
frame's 264 ms on the line, plus at most one capture buffer. ADR 10's frames take 72 ms.

## Delay: simulate the mic

Delay comes mostly from the line, not the Mac. A throwaway script can run the real
`firmware/mic.py` with the frame timing that `data_fixture.py` uses, a frame every
`FRAME_STEPS * 96 / 48000` seconds plus a small gap, and report when each press or handle
position would be heard. Results on 2026-12-17, with ADR 8's link (fixed since by ADR 10):

- A press with nothing else going on: about 280 ms.
- A second Mode press 0.25 s after the first: about 1.1 s, because every event goes out twice
  and each copy holds the line for a whole frame.
- A full squeeze: four updates 270 ms apart.

How often the firmware's loop runs isn't known. Since ADR 10 the handle position is smoothed
over time, so that no longer matters for the delay.

## On the mic itself

- Ask the user first, once, and keep it to one problem. Prefer a read that needs nothing from
  them; when it needs a squeeze or a press, ask for it at the moment it's needed.
- Stop `code.py` with Ctrl-C over `/dev/cu.usbmodem1101`, read in the REPL, then send Ctrl-D to
  restart it and check its start line. For example, the raw handle position:
  `import analogio, board; analogio.AnalogIn(board.HANDLE_POSITION).value`.
- To log through a squeeze, send a short loop in paste mode (Ctrl-E, the code, Ctrl-D) that waits
  for the handle and stops on its own after it's released. Count samples rather than trusting
  `time.monotonic()`, which once fell far behind in the REPL. Always restart `code.py` at the end,
  also when nothing happened.
- Try app changes in the installed `~/Applications/Tinktone.app`, which holds the Microphone and
  Accessibility permissions, not in a copy from `dist/`.

Keep loop scripts and probes out of git: put them in the scratchpad, or list them in
`.git/info/exclude`.
