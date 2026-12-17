# The mic's settings, which Tinktone reads and changes over the settings port, and how the mic
# keeps them in the chip's non-volatile memory (ADR 8). code.py feeds it what arrives on the port
# and writes back its replies; docs/mic-settings.md describes the requests.
# Runs on the mic (CircuitPython) and in the tests (Python 3), so it uses only what both have.
#
# A request is one line of text, answered with one line: "ok ..." or "error ...". A set is
# answered only once the new value is saved, so an "ok" always means it is kept.

import mic
import protocol

# Longer lines are refused whole, so nothing that arrives can make the mic run out of memory.
LINE_LIMIT = 64

# The sleep time in seconds: from one minute to one hour.
SLEEP_AFTER_MIN_S = 60
SLEEP_AFTER_MAX_S = 3600

# The stored record: MAGIC, the LAYOUT, the sleep time in seconds (2 bytes, high byte first),
# then the CRC-16 of all that (2 bytes). A blank, damaged or unknown record means the defaults.
MAGIC = b"TT"
LAYOUT = 1
RECORD_BYTES = 7


def _record(sleep_after_s):
    body = MAGIC + bytes((LAYOUT, sleep_after_s >> 8, sleep_after_s & 0xFF))
    check = protocol.crc16(body)
    return body + bytes((check >> 8, check & 0xFF))


def _read_record(data):
    """The stored sleep time in seconds, or None when `data` holds no valid record."""
    if data is None or len(data) < RECORD_BYTES:
        return None
    data = bytes(data[:RECORD_BYTES])
    if data[:2] != MAGIC or data[2] != LAYOUT:
        return None
    if protocol.crc16(data[:5]) != (data[5] << 8) | data[6]:
        return None
    value = (data[3] << 8) | data[4]
    if not SLEEP_AFTER_MIN_S <= value <= SLEEP_AFTER_MAX_S:
        return None
    return value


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
        value = _read_record(stored)
        self._saved_value = mic.SLEEP_AFTER_MS // 1000 if value is None else value
        self.sleep_after_s = self._saved_value
        self._line = bytearray()
        self._too_long = False
        self._waiting = 0

    @property
    def unsaved(self):
        """Whether a changed value waits to be saved."""
        return self.sleep_after_s != self._saved_value

    def record(self):
        """The bytes to save."""
        return _record(self.sleep_after_s)

    def saved(self):
        """The record was saved: the replies to the sets that waited for it."""
        self._saved_value = self.sleep_after_s
        return self._release()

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
            return [self._sleep_after()]
        if len(words) == 3 and words[0] == "set" and words[1] == "sleep_after_s":
            if not _whole_number(words[2]):
                return ["error not a number"]
            value = int(words[2])
            if not SLEEP_AFTER_MIN_S <= value <= SLEEP_AFTER_MAX_S:
                return ["error out of range"]
            self.sleep_after_s = value
            self._waiting += 1
            return [] if self.unsaved else self._release()
        return ["error unknown"]

    def _release(self):
        replies = [self._sleep_after()] * self._waiting
        self._waiting = 0
        return replies

    def _sleep_after(self):
        return "ok sleep_after_s=%d" % self.sleep_after_s
