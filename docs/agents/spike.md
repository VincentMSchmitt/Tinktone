# Run a spike on the mic

How to build, run and measure a spike that needs the mic, such as a new way to send messages
over the line-out. For agents. Written after `spike/faster-link` (2026-12-17).

## Before you start

- Ask the user whether they will take part. Don't hand them press sequences or start recordings
  they didn't agree to. Prefer measurements that run on their own, and ask for each squeeze or
  stretch of talking at the moment it's needed.
- The mic disk and the serial console need the USB cable, which the user usually keeps unplugged:
  with the USB audio adapter it forms a ground loop that adds noise to the input. Ask them to plug
  it in, and say that the measurement then includes that noise.
- Check `/Volumes/TINKTONE/boot_out.txt` (`/Volumes/CIRCUITPY` before `boot.py` renamed it) for the CircuitPython version, and back up `code.py`,
  `mic.py` and `protocol.py` from the mic disk.

## Lay out the spike

- Work in a worktree on a new branch `spike/<name>`, in
  `../.worktrees/spike-<name>/Tinktone`, with the files in `spike/<name>/`.
- Write the mic side as its own `code.py`. Copy the codec setup and startup order from
  `firmware/code.py` (I2SOut, then the codec, then the mic input), and keep the voice muted
  unless the spike needs it.
- Put what both sides share, such as a frame format, in one module that runs on CircuitPython
  and Python 3, and copy it to the mic disk next to `code.py`.
- Make sample buffers once at startup. Building them while sending stalls the audio.
- On the mic, use `time.monotonic_ns()` for schedules. `time.monotonic()` once fell far behind
  in the REPL.
- Keep recordings in `spike/<name>/data/` and list that folder in `.git/info/exclude`.

## Run it

1. Quit Tinktone if the spike plays anything from 18 to 19.5 kHz. Tinktone takes that for the pilot,
   counts the handle as held and starts a dictation.
2. Copy the spike's files to the mic disk. CircuitPython restarts `code.py` by itself.
3. Check the start over the serial console `/dev/cu.usbmodem1101`: send Ctrl-C, then Ctrl-D,
   and read for about 5 s. Look for the spike's start line and no traceback. `overflow` means
   the mic's audio input fell behind.
4. Record the USB adapter as raw 48 kHz 16-bit mono:

   ```sh
   ffmpeg -hide_banner -loglevel error -f avfoundation -i ":USB Audio Device" \
     -t SECONDS -ac 1 -ar 48000 -f s16le -y data/NAME.raw
   ```

5. Make a short trial recording (2 to 3 minutes) and analyze it before any long run.

## Analyze

- Python 3 has no numpy here. Pure Python is fast enough for short recordings; for 30 minutes,
  write the analyzer in Swift and build it with `swiftc -O`.
- Check the analyzer first on a made-up recording with a known answer: noise, short bursts of
  interference and the mic's clock 0.02 % slow.
- A made-up signal is not enough. On the real line each 2 ms step blurs into the next, so a
  decoder tuned on clean signals can miss many real frames. Find frames by which pitch is
  strongest in each sync step, not by how clean the steps sound, and check the trial run's
  timeline: air time with no frame decoded means the decoder missed it.
- Run your own scripts with `PYTHONDONTWRITEBYTECODE=1 python3`, not `python3 -I`, which can't
  import a module next to the script.

## Put everything back

1. Copy `firmware/code.py`, `mic.py` and `protocol.py` from `main` to the mic disk, delete the
   spike's own files there, and check the start line: `tinktone firmware: 16 pitches …`.
2. Reopen Tinktone from `~/Applications/Tinktone.app`.
3. Commit the spike to its branch and write the result into its README. Never merge it.
