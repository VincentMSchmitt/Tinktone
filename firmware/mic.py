# What the mic does with its controls, without the hardware: mode and slot, the LEDs, the voice
# level, and which message to send next. code.py feeds it the readings and plays its messages.
# Runs on the mic (CircuitPython) and in the tests (Python 3).

import protocol

# Each event goes out twice, so one lost frame doesn't lose it.
EVENT_COPIES = 2
# After anything changes, the state goes out this many times on its own.
STATE_REPEATS = 2
# At most this many messages wait; when more come, the oldest are dropped. Every message carries
# the whole state, so the newest one is always right.
QUEUE_LIMIT = 8

# The handle position sensor swings only across part of its range: about 32370 counts released and
# 29850 fully squeezed (CircuitPython's board file for the EP-2350; not measured here). This mic
# rests nearer 31900 (diagnostic log, 2026-12-16), so the firmware learns where the handle rests
# while it is released, and keeps the board file's span below that until it sees the handle go
# further.
POSITION_REST = 32370
POSITION_FULL = 29850
# A reading must move this far (of 255) to count as a change, so noise doesn't flood the line.
POSITION_DEADBAND = 4
# At rest the sensor wobbles by about 18 of 255 (seen in the diagnostic log, 2026-12-16), so the
# position is smoothed: each reading moves it by this share of the difference.
POSITION_SMOOTHING = 0.03
KNOB_DEADBAND = 3

# The knob sets the voice level in proportion to how far it is turned, so halfway is about
# -6 dB. Turned fully down it mutes the voice.
KNOB_MUTE = 3


def position_from_raw(raw, rest, span):
    """0 released to 255 fully squeezed, for a sensor that reads rest released and span counts
    less fully squeezed."""
    value = int((rest - raw) * 255 // span)
    return min(255, max(0, value))


def knob_from_raw(raw):
    """0 turned fully down to 255 fully up, from a 16-bit reading."""
    return min(255, max(0, raw >> 8))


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
        self._number = 0
        self._queue = []
        self._repeats = STATE_REPEATS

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

    def set_handle(self, held):
        """Whether the handle is held."""
        switches = self.switches & ~protocol.HELD
        if held:
            switches |= protocol.HELD
        if switches != self.switches:
            self.switches = switches
            self._repeats = STATE_REPEATS

    def set_position(self, raw):
        """While the handle is held, its smoothed position. Released, it is always 0, so the
        sensor's wobble at rest sends nothing, and the reading teaches where the handle rests."""
        if not self.held:
            self._smoothed = None
            if self._rest is None:
                self._rest = raw
            else:
                self._rest += (raw - self._rest) * POSITION_SMOOTHING
            if self.position != 0:
                self.position = 0
                self._repeats = STATE_REPEATS
            return
        if self._smoothed is None:
            self._smoothed = raw
        else:
            self._smoothed += (raw - self._smoothed) * POSITION_SMOOTHING
        rest = POSITION_REST if self._rest is None else self._rest
        self._span = max(self._span, rest - self._smoothed)
        value = position_from_raw(self._smoothed, rest, self._span)
        if abs(value - self.position) >= POSITION_DEADBAND or (
            value != self.position and value in (0, 255)
        ):
            self.position = value
            self._repeats = STATE_REPEATS

    def set_knob(self, raw):
        """True when the knob moved far enough to change the voice level."""
        value = knob_from_raw(raw)
        if abs(value - self.knob) >= KNOB_DEADBAND or (value != self.knob and value in (0, 255)):
            self.knob = value
            self._repeats = STATE_REPEATS
            return True
        return False

    def next_message(self):
        """The next message to send, or None when there is nothing to say."""
        if self._queue:
            return self._queue.pop(0)
        if self._repeats:
            self._repeats -= 1
            return self._message(protocol.STATE, 0)
        return None

    def _event(self, kind, control):
        self._number = (self._number + 1) & 0x0F
        message = self._message(kind, control)
        for _ in range(EVENT_COPIES):
            self._queue.append(message)
        while len(self._queue) > QUEUE_LIMIT:
            self._queue.pop(0)
        self._repeats = STATE_REPEATS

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
