"""Writes the recording that Tinktone's decoder tests replay: what the Tinktone firmware sends for
waking up, a few presses and going to sleep, as the Mac would hear it.

    python3 firmware/tests/data_fixture.py

writes Tests/TinktoneTests/Fixtures/mic-data.wav (48 kHz, 16-bit, one channel) and
mic-data.json, which lists every message sent, when the handle is held, and when the pilot
starts each pitch while the handle is squeezed and eased off. The messages and the pilot come
from mic.py and the frames from protocol.py, so the Swift decoder is checked against the same
code the mic runs. Added to the signal, as the robust-link spike measured or assumed: the data
10 dB weaker than sent, the adapter's noise, loud speech through the mic's voice filter while
the handle is held, 8 interference bursts a second, and the mic's clock 0.02 % slow.
"""

import json
import math
import os
import random
import sys
import wave

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))

import mic  # noqa: E402
import protocol  # noqa: E402

RATE = protocol.RATE
STEP = protocol.SAMPLES_PER_STEP
DATA_LEVEL = 1800
PILOT_LEVEL = 1400
STRETCH = 1.0002
OUT = os.path.join(os.path.dirname(os.path.dirname(HERE)), "Tests", "TinktoneTests", "Fixtures")


def lowpass(samples, frequency, stages):
    w = 2 * math.pi * frequency / RATE
    alpha = math.sin(w) / (2 * 0.7071)
    b0 = b2 = (1 - math.cos(w)) / 2
    b1 = 1 - math.cos(w)
    a0, a1, a2 = 1 + alpha, -2 * math.cos(w), 1 - alpha
    for _ in range(stages):
        x1 = x2 = y1 = y2 = 0.0
        out = []
        for x in samples:
            y = (b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2) / a0
            x2, x1, y2, y1 = x1, x, y1, y
            out.append(y)
        samples = out
    return samples


def script():
    """What happens on the mic, as (seconds from the start, action)."""
    return [
        (0.0, "start"),
        (0.8, "hold"),
        (1.0, ("press", protocol.SLOT_BUTTON)),
        (1.1, ("release", protocol.SLOT_BUTTON)),
        (2.4, ("press", protocol.EXECUTE_BUTTON)),
        (2.5, ("press", protocol.MODE_BUTTON)),
        (2.6, ("release", protocol.EXECUTE_BUTTON)),
        (2.6, ("release", protocol.MODE_BUTTON)),
        (5.0, "release handle"),
        (6.6, "sleep"),
    ]


REST, FULL = 31900, 29380  # the handle position sensor released and fully squeezed


def handle(seconds):
    """The handle position sensor's reading: squeezed fully from 0.8 to 1.2 s, eased back to
    halfway from 2.0 to 2.3 s, and back at rest by 5.0 s."""
    def between(a, b, t0, t1):
        return a + (b - a) * min(1.0, max(0.0, (seconds - t0) / (t1 - t0)))
    if seconds < 2.0:
        return int(between(REST, FULL, 0.8, 1.2))
    if seconds < 4.6:
        return int(between(FULL, (REST + FULL) // 2, 2.0, 2.3))
    return int(between((REST + FULL) // 2, REST, 4.6, 5.0))


def main():
    random.seed(8)
    seconds = 7.5
    total = int(RATE * seconds)
    signal = [random.gauss(0, 40) for _ in range(total)]

    state = mic.Mic()
    actions = script()
    sent = []
    pilot = []  # (seconds, pitch) whenever the pilot starts, changes pitch or stops
    held_from = held_to = None
    at = 0  # where the next frame may start, in samples
    steps = [[DATA_LEVEL * math.sin(2 * math.pi * f * i / RATE) for i in range(STEP)]
             for f in protocol.PITCHES]
    frame = protocol.FRAME_STEPS * STEP
    pitch, phase = None, 0.0
    clock = 0
    while clock < total - frame * 2:
        while actions and actions[0][0] * RATE <= clock:
            _, action = actions.pop(0)
            if action == "hold":
                state.set_handle(True)
                held_from = clock
            elif action == "release handle":
                state.set_handle(False)
                held_to = clock
            elif action == "sleep":
                state.sleep()
            elif action != "start":
                kind, control = action
                (state.press if kind == "press" else state.release)(control)
        # The firmware's loop: a reading every 2 ms, then the pilot, then the next frame.
        state.set_position(handle(clock / RATE), clock * 1000 // RATE)
        if state.pilot_pitch != pitch:
            pitch, phase = state.pilot_pitch, 0.0  # a new looped sound starts from its beginning
            pilot.append([round(clock / RATE, 4), pitch or 0])
        for i in range(clock, clock + STEP):
            if pitch:
                signal[i] += PILOT_LEVEL * math.sin(phase)
                phase += 2 * math.pi * pitch / RATE
        if clock >= at:
            message = state.next_message()
            if message is not None:
                for k, step in enumerate(protocol.frame_steps(message)):
                    for j, v in enumerate(steps[step]):
                        signal[clock + int((k * STEP + j) * STRETCH)] += v
                sent.append({"at": round(clock / RATE, 4), "message": message.hex()})
                # The firmware's loop notices the frame ended within a few milliseconds.
                at = clock + int(frame * STRETCH) + 150
        clock += STEP

    speech_from, speech_to = held_from + RATE // 4, held_to - RATE // 4
    speech = lowpass([random.uniform(-25000, 25000) for _ in range(speech_from, speech_to)], 7000, 4)
    for i, v in enumerate(speech):
        signal[speech_from + i] += v
    for _ in range(int(8 * seconds)):
        start = random.randrange(total - RATE // 1000)
        for i in range(start, start + random.randint(RATE * 3 // 10000, RATE // 1000)):
            signal[i] += random.gauss(0, 1800)

    with wave.open(os.path.join(OUT, "mic-data.wav"), "wb") as out:
        out.setnchannels(1)
        out.setsampwidth(2)
        out.setframerate(RATE)
        out.writeframes(b"".join(
            int(max(-32768, min(32767, v))).to_bytes(2, "little", signed=True) for v in signal))
    with open(os.path.join(OUT, "mic-data.json"), "w") as out:
        json.dump({
            "held": [round(held_from / RATE, 4), round(held_to / RATE, 4)],
            "messages": sent,
            "pilot": pilot,
        }, out, indent=2)
        out.write("\n")
    print("%d messages, handle held %.2f-%.2f s" % (len(sent), held_from / RATE, held_to / RATE))


if __name__ == "__main__":
    main()
