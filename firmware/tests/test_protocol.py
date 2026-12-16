import unittest

import protocol


def message(**fields):
    values = dict(kind=protocol.PRESS, number=5, control=protocol.EXECUTE_BUTTON, mode=2, slot=3,
                  switches=protocol.HELD | protocol.EXECUTE_DOWN, position=200, knob=17)
    values.update(fields)
    return protocol.encode_message(**values)


def payload(bits):
    return bits[protocol.LEAD_BITS + len(protocol.SYNC):]


class MessageTests(unittest.TestCase):
    def test_round_trip_keeps_every_field(self):
        decoded = protocol.decode_message(message())
        self.assertEqual(decoded, {
            "kind": protocol.PRESS, "number": 5, "control": protocol.EXECUTE_BUTTON, "mode": 2,
            "slot": 3, "switches": protocol.HELD | protocol.EXECUTE_DOWN, "position": 200,
            "knob": 17,
        })

    def test_every_mode_and_slot_survive(self):
        for mode in range(protocol.MODES + 1):
            for slot in range(1, protocol.SLOTS + 1):
                decoded = protocol.decode_message(message(mode=mode, slot=slot))
                self.assertEqual((decoded["mode"], decoded["slot"]), (mode, slot))

    def test_event_number_wraps_at_16(self):
        self.assertEqual(protocol.decode_message(message(number=17))["number"], 1)

    def test_message_has_fixed_length(self):
        self.assertEqual(len(message()), protocol.MESSAGE_BYTES)


class FrameTests(unittest.TestCase):
    def test_frame_starts_with_lead_and_sync(self):
        bits = protocol.frame_bits(message())
        self.assertEqual(bits[:protocol.LEAD_BITS], [1] * protocol.LEAD_BITS)
        self.assertEqual(tuple(bits[protocol.LEAD_BITS:protocol.LEAD_BITS + 16]), protocol.SYNC)
        self.assertEqual(len(bits), protocol.FRAME_BITS)

    def test_clean_frame_decodes(self):
        sent = message()
        received, repaired, intact = protocol.decode_payload(payload(protocol.frame_bits(sent)))
        self.assertEqual((received, repaired, intact), (sent, 0, True))

    def test_burst_of_neighbouring_wrong_bits_is_repaired(self):
        # Interleaving spreads a burst as long as there are code words over different words.
        sent = message()
        bits = payload(protocol.frame_bits(sent))
        words = 2 * (protocol.MESSAGE_BYTES + 2)
        for i in range(40, 40 + words):
            bits[i] ^= 1
        received, repaired, intact = protocol.decode_payload(bits)
        self.assertEqual((received, repaired, intact), (sent, words, True))

    def test_two_wrong_bits_in_one_word_fail_the_crc(self):
        bits = payload(protocol.frame_bits(message()))
        words = 2 * (protocol.MESSAGE_BYTES + 2)
        bits[0] ^= 1
        bits[words] ^= 1  # the same code word, one row later
        _, _, intact = protocol.decode_payload(bits)
        self.assertFalse(intact)

    def test_frame_lasts_about_a_quarter_second_at_500_bits(self):
        self.assertEqual(protocol.FRAME_BITS, 132)


class CRCTests(unittest.TestCase):
    def test_crc16_ccitt_false_check_value(self):
        self.assertEqual(protocol.crc16(b"123456789"), 0x29B1)


if __name__ == "__main__":
    unittest.main()
