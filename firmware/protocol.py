# The data the mic sends Tinktone over its line-out, above the voice (ADR 8).
#
# This module runs on the mic (CircuitPython) and in the tests (Python 3), so it uses only what
# both have. docs/mic-data-protocol.md describes the same format for the receiver.
#
# A message is MESSAGE_BYTES long: what happened, then the mic's whole state at that moment.
# A frame carries one message: LEAD_BITS of 1, the 16-bit SYNC word, then the message and its
# CRC-16, each byte as two 7-bit Hamming code words (one wrong bit in seven is repaired), and the
# code words interleaved, so neighbouring bits on the line belong to different code words.

LEAD_BITS = 4
SYNC = (0, 0, 1, 0, 1, 1, 0, 1, 1, 1, 0, 1, 0, 1, 0, 0)  # 0x2DD4
MESSAGE_BYTES = 6

# What happened, in the high nibble of byte 0.
STATE = 0  # nothing new: the state is repeated
PRESS = 1  # a control went down; byte 1 says which
RELEASE = 2  # a control came up; byte 1 says which

# The controls, as numbered in PRESS and RELEASE.
MODE_BUTTON = 0
SLOT_BUTTON = 1
EXECUTE_BUTTON = 2

# The switches in byte 3, one bit each.
MODE_DOWN = 0x01
SLOT_DOWN = 0x02
EXECUTE_DOWN = 0x04
HELD = 0x08  # the handle is held: squeezed, however little; released at rest

MODES = 4  # mode 0 is mode off, then modes 1-4
SLOTS = 4


def encode_message(kind, number, control, mode, slot, switches, position, knob):
    """The message bytes.

    `number` (0-15) counts events, so a receiver that gets the same event twice acts once.
    `mode` is 0 for mode off or 1-4, `slot` 1-4, `position` and `knob` 0-255.
    """
    return bytes((
        (kind << 4) | (number & 0x0F),
        control,
        (mode & 0x07) | (((slot - 1) & 0x03) << 3),
        switches,
        position,
        knob,
    ))


def decode_message(message):
    """A dict with the fields of encode_message."""
    return {
        "kind": message[0] >> 4,
        "number": message[0] & 0x0F,
        "control": message[1],
        "mode": message[2] & 0x07,
        "slot": ((message[2] >> 3) & 0x03) + 1,
        "switches": message[3],
        "position": message[4],
        "knob": message[5],
    }


def crc16(data):
    """CRC-16/CCITT-FALSE."""
    crc = 0xFFFF
    for byte in data:
        crc ^= byte << 8
        for _ in range(8):
            crc = ((crc << 1) ^ 0x1021) if crc & 0x8000 else crc << 1
            crc &= 0xFFFF
    return crc


def hamming_encode(nibble):
    """Seven bits p1 p2 d1 p3 d2 d3 d4 for four data bits."""
    d1, d2, d3, d4 = (nibble >> 3) & 1, (nibble >> 2) & 1, (nibble >> 1) & 1, nibble & 1
    return (d1 ^ d2 ^ d4, d1 ^ d3 ^ d4, d1, d2 ^ d3 ^ d4, d2, d3, d4)


def hamming_decode(bits):
    """The four data bits and whether a bit was repaired."""
    b = list(bits)
    syndrome = (b[0] ^ b[2] ^ b[4] ^ b[6]) | ((b[1] ^ b[2] ^ b[5] ^ b[6]) << 1) | (
        (b[3] ^ b[4] ^ b[5] ^ b[6]) << 2
    )
    if syndrome:
        b[syndrome - 1] ^= 1
    return (b[2] << 3) | (b[4] << 2) | (b[5] << 1) | b[6], syndrome != 0


def payload_bits(message):
    """The coded, interleaved bits for `message` and its CRC."""
    check = crc16(message)
    data = bytes(message) + bytes((check >> 8, check & 0xFF))
    words = []
    for byte in data:
        words.append(hamming_encode(byte >> 4))
        words.append(hamming_encode(byte & 0x0F))
    return [words[i][j] for j in range(7) for i in range(len(words))]


def frame_bits(message):
    """Every bit of the frame for `message`, in the order sent."""
    return [1] * LEAD_BITS + list(SYNC) + payload_bits(message)


PAYLOAD_BITS = 7 * 2 * (MESSAGE_BYTES + 2)
FRAME_BITS = LEAD_BITS + len(SYNC) + PAYLOAD_BITS


def decode_payload(bits):
    """The message, how many bits were repaired, and whether the CRC holds.

    `bits` are the PAYLOAD_BITS that follow the sync word.
    """
    count = 2 * (MESSAGE_BYTES + 2)
    nibbles, repaired = [], 0
    for i in range(count):
        nibble, fixed = hamming_decode([bits[j * count + i] for j in range(7)])
        nibbles.append(nibble)
        repaired += fixed
    data = bytes([(nibbles[k] << 4) | nibbles[k + 1] for k in range(0, count, 2)])
    message = data[:MESSAGE_BYTES]
    check = (data[MESSAGE_BYTES] << 8) | data[MESSAGE_BYTES + 1]
    return message, repaired, crc16(message) == check
