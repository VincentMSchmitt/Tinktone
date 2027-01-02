# What the mic does with its controls, without the hardware: mode and slot, the LEDs, the voice
# level, and which message to send next. code.py feeds it the readings and plays its messages.
# Runs on the mic (CircuitPython) and in the tests (Python 3).

import protocol

# Each event goes out twice, so one lost frame doesn't lose it. The copies wait until every
# newer event has gone out once.
EVENT_COPIES = 2
# After anything changes, the state goes out this many times on its own.
STATE_REPEATS = 2
# At most this many messages wait; when more come, the oldest copies are dropped, then the
# oldest events. Every message carries the whole state, so the newest one is always right.
QUEUE_LIMIT = 8

# The handle position sensor swings only across part of its range: about 32370 counts released and
# 29850 fully squeezed (CircuitPython's board file for the EP-2350; not measured here). This mic
# rests nearer 31900 (diagnostic log, 2026-12-16), so the firmware learns where the handle rests
# while it is released, and keeps the board file's span below that until it sees the handle go
# further.
POSITION_REST = 32370
POSITION_FULL = 29850
# At rest the sensor wobbles by about 18 of 255 (seen in the diagnostic log, 2026-12-16), so the
# position is smoothed over time, whatever the loop's pace: a change takes about this long, in
# milliseconds, to show by two thirds. The rest position is learned more slowly.
POSITION_TIME_MS = 25
REST_TIME_MS = 100
# The pilot moves to a new pitch only once the position is this share of a pitch's span past
# the current one, so a position between two pitches doesn't flicker.
PILOT_HYSTERESIS = 0.6
KNOB_DEADBAND = 3

# The knob sets the voice level in proportion to how far it is turned, so halfway is about
# -6 dB. Turned fully down it mutes the voice.
KNOB_MUTE = 3

# The mic switches off once it went unused for this long, in milliseconds, unless a computer is
# connected over USB (code.py). Batteries aren't charged in the mic, and nothing else ends their
# drain. Tinktone can change it over the settings port (settings.py).
SLEEP_AFTER_MS = 5 * 60 * 1000


# Before the mic resets for a new boot.py, a soft band of light runs through its LEDs in this
# many milliseconds: the mode LEDs from the top, then the slot LEDs from the top.
SWEEP_MS = 2000
SWEEP_LEDS = 8
# LED brightness looks even to the eye when the duty cycle follows this power of the level.
LED_GAMMA = 2.2


def sweep_levels(elapsed_ms):
    """How bright each LED is, from 0.0 to 1.0, `elapsed_ms` into the sweep: the mode LEDs top
    to bottom, then the slot LEDs top to bottom. The band's middle moves from a step before the
    first LED to a step after the last, so it fades in and out."""
    middle = -1 + (SWEEP_LEDS + 1) * min(max(elapsed_ms, 0), SWEEP_MS) / SWEEP_MS
    return [max(0.0, 1.0 - abs(led - middle)) for led in range(SWEEP_LEDS)]


def duty(level):
    """The 16-bit PWM duty cycle for a brightness from 0.0 to 1.0."""
    return int(65535 * level ** LED_GAMMA + 0.5)


def position_from_raw(raw, rest, span):
    """0 released to 255 fully squeezed, for a sensor that reads rest released and span counts
    less fully squeezed."""
    value = int((rest - raw) * 255 / span + 0.5)
    return min(255, max(0, value))


def knob_from_raw(raw):
    """0 turned fully down to 255 fully up, from a 16-bit reading."""
    return min(255, max(0, raw >> 8))


def listens_again(was_held, held, overflowed):
    """Whether to start the microphone input again. A write to the chip's flash can make it lose
    step with the clock, and then it gives noise until it is started again. So each time the
    handle is held it starts afresh, and after an overflow, which such a write brings."""
    return overflowed or (held and not was_held)


def voice_level(knob):
    """The voice's mixer level (0.0-1.0) for a knob value."""
    if knob < KNOB_MUTE:
        return 0.0
    return knob / 255


class Mic:
    def __init__(self):
        self.mode = 1  # 0: mode off, 1-4
        self.slot = 1  # 1-4
        self.switches = 0
        self.position = 0
        self.knob = 0
        self._smoothed = None
        self._rest = None
        self._span = POSITION_REST - POSITION_FULL
        self._read_at = None
        self._pilot = 0
        self._number = 0
        self._queue = []
        self._copies = []
        self._repeats = STATE_REPEATS
        self._used = True
        self._used_at = None
        self.sleep_after_ms = SLEEP_AFTER_MS
        self.wake()

    @property
    def held(self):
        return bool(self.switches & protocol.HELD)

    def red_leds(self):
        """The mode LEDs, top to bottom: filled up to the mode, none for mode off."""
        return tuple(i < self.mode for i in range(protocol.MODES))

    def white_leds(self):
        """The slot LEDs, top to bottom: filled up to the slot."""
        return tuple(i < self.slot for i in range(protocol.SLOTS))

    def press(self, control):
        if control == protocol.MODE_BUTTON:
            self.mode = (self.mode + 1) % (protocol.MODES + 1)
        elif control == protocol.SLOT_BUTTON:
            self.slot = self.slot % protocol.SLOTS + 1
        self.switches |= _DOWN[control]
        self._event(protocol.PRESS, control)

    def release(self, control):
        self.switches &= ~_DOWN[control]
        self._event(protocol.RELEASE, control)

    def used(self):
        """Something used the mic: the time until it sleeps starts again."""
        self._used = True

    def sleep_due(self, now):
        """Whether the mic went unused for sleep_after_ms at `now`, in milliseconds. A press, a
        release, the knob and used() are uses, and so is every moment the handle is held or a
        button is down."""
        if self._used or self.switches or self._used_at is None:
            self._used = False
            self._used_at = now
        return now - self._used_at >= self.sleep_after_ms

    def sleep(self):
        """Says that the mic is going to sleep."""
        self._event(protocol.SLEEP, protocol.PROTOCOL_VERSION)

    def wake(self):
        """Says that the mic woke up, and which protocol version it speaks."""
        self._event(protocol.WAKE, protocol.PROTOCOL_VERSION)

    def set_handle(self, held):
        """Whether the handle is held."""
        switches = self.switches & ~protocol.HELD
        if held:
            switches |= protocol.HELD
        if switches != self.switches:
            self.switches = switches
            self._repeats = STATE_REPEATS

    def set_position(self, raw, now):
        """A reading of the handle position sensor at `now`, in milliseconds. While the handle is
        held, it moves the smoothed position and the pilot's pitch, and sends nothing. Released,
        the position is 0, and the reading teaches where the handle rests."""
        elapsed = 0 if self._read_at is None else now - self._read_at
        self._read_at = now
        if not self.held:
            self._smoothed = None
            self._pilot = 0
            self.position = 0
            if self._rest is None:
                self._rest = raw
            else:
                self._rest += (raw - self._rest) * elapsed / (REST_TIME_MS + elapsed)
            return
        rest = POSITION_REST if self._rest is None else self._rest
        if self._smoothed is None:
            # The switch closes at the lightest squeeze: the handle starts from where it rests.
            self._smoothed = rest if self._rest is not None else raw
        self._smoothed += (raw - self._smoothed) * elapsed / (POSITION_TIME_MS + elapsed)
        self._span = max(self._span, rest - self._smoothed)
        self.position = position_from_raw(self._smoothed, rest, self._span)
        steps = len(protocol.PILOT_PITCHES) - 1
        target = (self.position * steps + 127) // 255
        if target != self._pilot and abs(self.position * steps / 255 - self._pilot) > PILOT_HYSTERESIS:
            self._pilot = target

    @property
    def pilot_pitch(self):
        """The pilot's pitch while the handle is held, else None."""
        return protocol.PILOT_PITCHES[self._pilot] if self.held else None

    def set_knob(self, raw):
        """True when the knob moved far enough to change the voice level."""
        value = knob_from_raw(raw)
        if abs(value - self.knob) >= KNOB_DEADBAND or (value != self.knob and value in (0, 255)):
            self.knob = value
            self._repeats = STATE_REPEATS
            self._used = True
            return True
        return False

    def next_message(self):
        """The next message to send, or None when there is nothing to say."""
        if self._queue:
            return self._queue.pop(0)
        if self._copies:
            return self._copies.pop(0)
        if self._repeats:
            self._repeats -= 1
            return self._message(protocol.STATE, 0)
        return None

    def _event(self, kind, control):
        self._number = (self._number + 1) & 0x0F
        message = self._message(kind, control)
        self._queue.append(message)
        for _ in range(EVENT_COPIES - 1):
            self._copies.append(message)
        while len(self._queue) + len(self._copies) > QUEUE_LIMIT:
            (self._copies or self._queue).pop(0)
        self._repeats = STATE_REPEATS
        self._used = True

    def _message(self, kind, control):
        return protocol.encode_message(
            kind, self._number, control, self.mode, self.slot, self.switches, self.position,
            self.knob,
        )


_DOWN = {
    protocol.MODE_BUTTON: protocol.MODE_DOWN,
    protocol.SLOT_BUTTON: protocol.SLOT_DOWN,
    protocol.EXECUTE_BUTTON: protocol.EXECUTE_DOWN,
}
