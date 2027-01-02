"""Writes the fixture that keeps the LED animations the same on the mic and in Tinktone.

    python3 firmware/tests/animation_fixture.py

writes Tests/TinktoneTests/Fixtures/led-animations.json: each animation in animations.py with its
length and the brightness of the eight LEDs every 50 ms. The tests here and Tinktone's compare
their own animations with it. Run it again after changing an animation.
"""

import json
import os
import sys

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))

import animations  # noqa: E402

STEP_MS = 50
OUT = os.path.join(os.path.dirname(os.path.dirname(HERE)), "Tests", "TinktoneTests", "Fixtures",
                   "led-animations.json")


def fixture():
    return [
        {
            "name": name,
            "length_ms": animations.length_ms(name),
            "levels": [
                [round(level, 4) for level in animations.levels(name, ms)]
                for ms in range(0, animations.length_ms(name) + 1, STEP_MS)
            ],
        }
        for name in animations.NAMES
    ]


if __name__ == "__main__":
    with open(OUT, "w") as file:
        file.write("[\n" + ",\n".join(json.dumps(a) for a in fixture()) + "\n]\n")
