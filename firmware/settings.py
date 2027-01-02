# The mic's settings, which Tinktone reads and changes over the settings port, and how the mic
# keeps them in the chip's non-volatile memory (ADR 8). code.py feeds it what arrives on the port
# and writes back its replies; docs/mic-settings.md describes the requests.
# Runs on the mic (CircuitPython) and in the tests (Python 3), so it uses only what both have.
#
# A request is one line of text, answered with one line: "ok ..." or "error ...". A set is
# answered only once the new value is saved, so an "ok" always means it is kept.
#
# While Tinktone copies new firmware onto the mic disk, it asks the mic to pause, then to reload
# or to switch off (ADR 8). Settings answers those and leaves the work to code.py.

import animations
import mic
import protocol

# Longer lines are refused whole, so nothing that arrives can make the mic run out of memory.
LINE_LIMIT = 64

# The sleep time in seconds: from one minute to one hour.
SLEEP_AFTER_MIN_S = 60
SLEEP_AFTER_MAX_S = 3600

# A pause keeps CircuitPython from restarting code.py while files change on the mic disk. It
# ends by itself after this long, in milliseconds, should Tinktone never end it.
PAUSE_MS = 60 * 1000

# A message still sounds for a while after code.py has played it: the mixer and the codec hold its
# end. This long after, in milliseconds, it is out for sure.
TAIL_MS = 200

# The settings by their names on the port.
SLEEP_AFTER = "sleep_after_s"
SWITCH_OFF = "switch_off_animation"
SWITCH_ON = "switch_on_animation"

# The stored record: MAGIC, the LAYOUT, the sleep time in seconds (2 bytes, high byte first), the
# animations for switching off and on by their places in animations.NAMES (1 byte each), then the
# CRC-16 of all that (2 bytes). A blank, damaged or unknown record means the defaults. Layout 1,
# before firmware 0.3.0, had no animations; its sleep time is still read.
MAGIC = b"TT"
LAYOUT = 2
RECORD_BYTES = 9
_BODY_BYTES = {1: 5, 2: 7}


def _defaults():
    return {SLEEP_AFTER: mic.SLEEP_AFTER_MS // 1000, SWITCH_OFF: "band", SWITCH_ON: "bloom"}


def _record(values):
    sleep_after_s = values[SLEEP_AFTER]
    body = MAGIC + bytes((LAYOUT, sleep_after_s >> 8, sleep_after_s & 0xFF,
                          animations.NAMES.index(values[SWITCH_OFF]),
                          animations.NAMES.index(values[SWITCH_ON])))
    check = protocol.crc16(body)
    return body + bytes((check >> 8, check & 0xFF))


def _read_record(data):
    """The settings that `data` holds, with the defaults for any it doesn't."""
    values = _defaults()
    if data is None or len(data) < 3:
        return values
    data = bytes(data[:RECORD_BYTES])
    end = _BODY_BYTES.get(data[2])
    if data[:2] != MAGIC or end is None or len(data) < end + 2:
        return values
    if protocol.crc16(data[:end]) != (data[end] << 8) | data[end + 1]:
        return values
    sleep_after_s = (data[3] << 8) | data[4]
    if SLEEP_AFTER_MIN_S <= sleep_after_s <= SLEEP_AFTER_MAX_S:
        values[SLEEP_AFTER] = sleep_after_s
    if data[2] >= 2:
        for key, place in ((SWITCH_OFF, data[5]), (SWITCH_ON, data[6])):
            if place < len(animations.NAMES):
                values[key] = animations.NAMES[place]
    return values


def _whole_number(text):
    if not text:
        return False
    for c in text:
        if c < "0" or c > "9":
            return False
    return True


class Settings:
    def __init__(self, stored):
        """`stored` is what the non-volatile memory holds (or None when there is none)."""
        self._values = _read_record(stored)
        self._saved_values = dict(self._values)
        self._line = bytearray()
        self._too_long = False
        # The names of the settings whose sets wait to be answered, in order.
        self._waiting = []
        self._request_for_code = None

    @property
    def sleep_after_s(self):
        return self._values[SLEEP_AFTER]

    @property
    def switch_off_animation(self):
        return self._values[SWITCH_OFF]

    @property
    def switch_on_animation(self):
        return self._values[SWITCH_ON]

    @property
    def unsaved(self):
        """Whether a changed value waits to be saved."""
        return self._values != self._saved_values

    def record(self):
        """The bytes to save."""
        return _record(self._values)

    def saved(self):
        """The record was saved: the replies to the sets that waited for it."""
        self._saved_values = dict(self._values)
        return self._release()

    def take_request(self):
        """What code.py should do now: "pause", "reload", "switch off" or None."""
        request, self._request_for_code = self._request_for_code, None
        return request

    def feed(self, data):
        """The replies to send now, for the bytes that arrived."""
        replies = []
        for byte in data:
            if byte == 0x0A:
                if self._too_long:
                    replies.append("error too long")
                else:
                    reply = self._answer(self._line)
                    if reply is not None:
                        replies += reply
                self._line = bytearray()
                self._too_long = False
            elif len(self._line) >= LINE_LIMIT:
                self._too_long = True
            else:
                self._line.append(byte)
        return replies

    def _answer(self, line):
        for byte in line:
            if (byte < 0x20 and byte not in (0x09, 0x0D)) or byte > 0x7E:
                return ["error not text"]
        try:
            return self._request(bytes(line).decode().split())
        except Exception:
            return ["error"]

    def _request(self, words):
        if not words:
            return None
        if words == ["hello"]:
            return ["ok tinktone %s protocol=%d" % (protocol.FIRMWARE_VERSION,
                                                    protocol.PROTOCOL_VERSION)]
        if words == ["get"]:
            return [self._say(SLEEP_AFTER)]
        if len(words) == 2 and words[0] == "get" and words[1] in self._values:
            return [self._say(words[1])]
        for request, reply in (("pause", "ok paused"), ("reload", "ok reloading"),
                               ("switch off", "ok switching off")):
            if words == request.split():
                self._request_for_code = request
                return [reply]
        if len(words) == 3 and words[0] == "set" and words[1] in self._values:
            value = words[2]
            if words[1] == SLEEP_AFTER:
                if not _whole_number(value):
                    return ["error not a number"]
                value = int(value)
                if not SLEEP_AFTER_MIN_S <= value <= SLEEP_AFTER_MAX_S:
                    return ["error out of range"]
            elif value not in animations.NAMES:
                return ["error not an animation"]
            self._values[words[1]] = value
            self._waiting.append(words[1])
            return [] if self.unsaved else self._release()
        return ["error unknown"]

    def _release(self):
        replies = [self._say(key) for key in self._waiting]
        self._waiting = []
        return replies

    def _say(self, key):
        return "ok %s=%s" % (key, self._values[key])


class SaveMoment:
    """When a changed setting may be saved. Saving stalls the audio for about 40 ms, which damages
    a message that is still on its way out."""

    def __init__(self):
        self._busy_at = None

    def comes(self, now_ms, held, playing):
        """True while the handle is released and the last message is out. Ask on every pass of
        the loop, so that it knows when the mic last sent something."""
        if held or playing:
            self._busy_at = now_ms
            return False
        return self._busy_at is None or now_ms - self._busy_at >= TAIL_MS


class Pause:
    """When a pause that Tinktone didn't end is over."""

    def __init__(self):
        self._until_ms = None

    def start(self, now_ms):
        self._until_ms = now_ms + PAUSE_MS

    def over(self, now_ms):
        """True once, when the pause has run its time."""
        if self._until_ms is None or now_ms < self._until_ms:
            return False
        self._until_ms = None
        return True
