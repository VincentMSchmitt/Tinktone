# The data the mic sends Tinktone over its line-out, above the voice (ADR 8, ADR 10).
#
# This module runs on the mic (CircuitPython) and in the tests (Python 3), so it uses only what
# both have. docs/mic-data-protocol.md describes the same format for the receiver.
#
# A message is MESSAGE_BYTES long: what happened, then the mic's whole state at that moment.
# A frame carries one message as 2 ms steps, each one of 16 PITCHES: the SYNC_STEPS, then the
# message and its CRC-16, each byte as two 7-bit Hamming code words (one wrong bit in seven is
# repaired), interleaved so the 4 bits of a step belong to 4 different code words, and
# Gray-coded so a neighbouring pitch costs one bit.
#
# While the handle is held, the pilot plays at one of PILOT_PITCHES: its pitch says how far
# the handle is squeezed.

RATE = 48000
SAMPLES_PER_STEP = 96  # 2 ms; every data pitch fits a whole number of cycles
PITCHES = tuple(range(9000, 16501, 500))
BITS_PER_STEP = 4
SYNC_STEPS = (0, 9, 3, 14, 6, 11, 1, 12)
PILOT_PITCHES = tuple(range(18000, 19501, 50))
PILOT_SAMPLES = 960  # 20 ms; every pilot pitch fits a whole number of cycles
MESSAGE_BYTES = 6

# What happened, in the high nibble of byte 0.
STATE = 0  # nothing new: the state is repeated
PRESS = 1  # a control went down; byte 1 says which
RELEASE = 2  # a control came up; byte 1 says which
SLEEP = 3  # the mic is about to switch itself off; byte 1 is PROTOCOL_VERSION
WAKE = 4  # the mic has switched on; byte 1 is PROTOCOL_VERSION

# Which messages and settings requests the firmware understands, sent with SLEEP and WAKE and
# in the answer to hello. Raise it only when they change. 2: the settings port. 3: pause, reload
# and switch off, for firmware updates. 4: the LED animations.
PROTOCOL_VERSION = 4
# Which firmware this is, in semantic versioning, sent only in the answer to hello. Raise it with
# every change to the firmware, and name it in the CHANGELOG.
FIRMWARE_VERSION = "0.3.0"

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


PAYLOAD_BITS = 7 * 2 * (MESSAGE_BYTES + 2)
PAYLOAD_STEPS = PAYLOAD_BITS // BITS_PER_STEP
FRAME_STEPS = len(SYNC_STEPS) + PAYLOAD_STEPS


def frame_steps(message):
    """The pitch index (0-15) of every step of the frame for `message`, in the order sent."""
    bits = payload_bits(message)
    steps = list(SYNC_STEPS)
    for i in range(0, PAYLOAD_BITS, BITS_PER_STEP):
        value = (bits[i] << 3) | (bits[i + 1] << 2) | (bits[i + 2] << 1) | bits[i + 3]
        steps.append(value ^ (value >> 1))
    return steps


def decode_steps(steps):
    """The message, how many bits were repaired, and whether the CRC holds, from the
    PAYLOAD_STEPS that follow the sync steps."""
    bits = []
    for step in steps:
        value = step ^ (step >> 1) ^ (step >> 2) ^ (step >> 3)
        bits += [(value >> 3) & 1, (value >> 2) & 1, (value >> 1) & 1, value & 1]
    return decode_payload(bits)


def pilot_pitch(position):
    """The pilot's pitch for a handle position from 0 to 255."""
    return PILOT_PITCHES[(position * (len(PILOT_PITCHES) - 1) + 127) // 255]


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
