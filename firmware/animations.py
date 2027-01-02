# The animations the mic can play on its LEDs when it switches on and off, without the hardware.
# Users pick one for each in Tinktone's Settings -> Hardware. MicAnimation.swift draws the same ones
# there, and the tests of both compare them with one fixture (tests/animation_fixture.py).
# Runs on the mic (CircuitPython) and in the tests (Python 3).

import math

LEDS = 8
# LED brightness looks even to the eye when the duty cycle follows this power of the level.
LED_GAMMA = 2.2


def _clamp(x):
    return min(1.0, max(0.0, x))


def _ease(x):
    x = _clamp(x)
    return x * x * (3 - 2 * x)


def _band(led, middle, width=1.0):
    return _clamp(1 - abs(led - middle) / width)


def _swell(p, start, end):
    """Up and down again between `start` and `end`."""
    if p < start or p > end:
        return 0.0
    return math.sin(math.pi * (p - start) / (end - start)) ** 2


# Each says how bright an LED is, from 0.0 to 1.0, at the share `p` of the animation's time. The
# LEDs count from the top: the mode LEDs 0-3, then the slot LEDs 4-7. All start and end dark.

def _light_band(led, p):
    return _band(led, -1 + 9 * p)


def _comet(led, p):
    behind = -1 + 13 * p - led
    return _clamp(1 + behind) if behind < 0 else _clamp(1 - behind / 4.5)


def _there_and_back(led, p):
    return _band(led, -1.3 + 9.3 * math.sin(math.pi * p), 1.3)


def _two_bands(led, p):
    return _band(led % 4, -1 + 5 * p)


def _bloom(led, p):
    return _ease(p * 9 - abs(led - 3.5)) * (1 - _ease((p - 0.6) / 0.4))


def _old_tv(led, p):
    half = (1 - _clamp((p - 0.3) / 0.45)) * 4.5
    return _ease(p / 0.15) * _ease(half - abs(led - 3.5) + 1) * (1 - _ease((p - 0.75) / 0.25))


def _breath(led, p):
    return _swell(p, 0, 1)


def _heartbeat(led, p):
    return _swell(p, 0, 0.32) + 0.55 * _swell(p, 0.36, 0.85)


def _fill_and_drain(led, p):
    return _ease(p * 18 - led) if p < 0.5 else 1 - _ease((p - 0.5) * 18 - led)


def _drops(led, p):
    # Each light falls to the one below it, so the falls get shorter: 8 + 7 + ... + 1 = 36 steps.
    falling = p / 0.85 * 36
    landed = 0
    while landed < LEDS and falling >= LEDS - landed:
        falling -= LEDS - landed
        landed += 1
    level = 1.0 if LEDS - 1 - led < landed else 0.0
    if landed < LEDS:
        level = max(level, _band(led, falling - 1))
    return level * (1 - _ease((p - 0.85) / 0.15))


_SPARKLE_ORDER = (3, 0, 6, 2, 5, 1, 7, 4)


def _sparkle(led, p):
    order = _SPARKLE_ORDER[led] / 7
    first = order * 0.45
    second = 0.4 + order * 3 % 1 * 0.35
    return max(_swell(p, first, first + 0.25), 0.8 * _swell(p, second, second + 0.25))


def _handover(led, p):
    return _swell(p, 0, 0.62) if led < 4 else _swell(p, 0.38, 1)


# An animation's place in this list is what the mic stores (settings.py), so never reorder it or
# take one out: add new ones at the end. Its name is what the settings port calls it.
_ALL = (
    ("none", 0, None),
    ("band", 2000, _light_band),
    ("comet", 1400, _comet),
    ("there_and_back", 2400, _there_and_back),
    ("two_bands", 1400, _two_bands),
    ("bloom", 1600, _bloom),
    ("old_tv", 1000, _old_tv),
    ("breath", 2600, _breath),
    ("heartbeat", 1300, _heartbeat),
    ("fill_and_drain", 2000, _fill_and_drain),
    ("drops", 3400, _drops),
    ("sparkle", 2200, _sparkle),
    ("handover", 1800, _handover),
)
NAMES = tuple(name for name, _, _ in _ALL)


def length_ms(name):
    """How long the animation takes, in milliseconds."""
    return _ALL[NAMES.index(name)][1]


def levels(name, elapsed_ms):
    """How bright each LED is, from 0.0 to 1.0, `elapsed_ms` into the animation: the mode LEDs
    top to bottom, then the slot LEDs top to bottom."""
    _, length, level = _ALL[NAMES.index(name)]
    if level is None:
        return [0.0] * LEDS
    p = _clamp(elapsed_ms / length)
    return [_clamp(level(led, p)) for led in range(LEDS)]


def duty(level):
    """The 16-bit PWM duty cycle for a brightness from 0.0 to 1.0."""
    return int(65535 * level ** LED_GAMMA + 0.5)


def set_pattern(words, level):
    """Fills `words`, 32 bits each, with one period of light: the first bits are on, as many as
    the brightness needs. Any light at all gets at least one bit."""
    bits = len(words) * 32
    on = (duty(level) * bits + 32767) // 65535
    if on == 0 and level > 0:
        on = 1
    for i in range(len(words)):
        count = min(32, max(0, on - 32 * i))
        words[i] = 0xFFFFFFFF >> (32 - count) if count else 0
