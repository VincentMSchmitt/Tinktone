import unittest

import protocol


def message(**fields):
    values = dict(kind=protocol.PRESS, number=5, control=protocol.EXECUTE_BUTTON, mode=2, slot=3,
                  switches=protocol.HELD | protocol.EXECUTE_DOWN, position=200, knob=17)
    values.update(fields)
    return protocol.encode_message(**values)


def payload(steps):
    return steps[len(protocol.SYNC_STEPS):]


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
    def test_frame_starts_with_the_sync_steps(self):
        steps = protocol.frame_steps(message())
        self.assertEqual(tuple(steps[:len(protocol.SYNC_STEPS)]), protocol.SYNC_STEPS)
        self.assertEqual(len(steps), protocol.FRAME_STEPS)
        self.assertTrue(all(0 <= step < len(protocol.PITCHES) for step in steps))

    def test_clean_frame_decodes(self):
        sent = message()
        received, repaired, intact = protocol.decode_steps(payload(protocol.frame_steps(sent)))
        self.assertEqual((received, repaired, intact), (sent, 0, True))

    def test_any_one_wrong_step_is_repaired(self):
        sent = message()
        clean = payload(protocol.frame_steps(sent))
        for at in range(len(clean)):
            for pitch in range(len(protocol.PITCHES)):
                steps = list(clean)
                steps[at] = pitch
                received, _, intact = protocol.decode_steps(steps)
                self.assertEqual((received, intact), (sent, True), (at, pitch))

    def test_four_neighbouring_wrong_steps_are_repaired(self):
        # 8 ms of interference: 16 bits, one in each code word.
        sent = message()
        steps = payload(protocol.frame_steps(sent))
        for at in range(10, 14):
            steps[at] = (steps[at] + 5) % len(protocol.PITCHES)
        received, _, intact = protocol.decode_steps(steps)
        self.assertEqual((received, intact), (sent, True))

    def test_a_neighbouring_pitch_costs_one_bit(self):
        sent = message()
        steps = payload(protocol.frame_steps(sent))
        steps[3] = steps[3] + 1 if steps[3] < len(protocol.PITCHES) - 1 else steps[3] - 1
        _, repaired, intact = protocol.decode_steps(steps)
        self.assertEqual((repaired, intact), (1, True))

    def test_two_wrong_bits_in_one_word_fail_the_crc(self):
        # Code word 0 holds the first bit of steps 0 and 4. In Gray code, flipping a step's
        # first bit flips the top two bits of its pitch index.
        steps = payload(protocol.frame_steps(message()))
        steps[0] ^= 0b1100
        steps[4] ^= 0b1100
        _, _, intact = protocol.decode_steps(steps)
        self.assertFalse(intact)

    def test_frame_lasts_72_ms(self):
        self.assertEqual(protocol.FRAME_STEPS * protocol.SAMPLES_PER_STEP * 1000 // protocol.RATE, 72)

    def test_every_data_pitch_is_a_whole_number_of_cycles_per_step(self):
        for pitch in protocol.PITCHES:
            self.assertEqual(pitch * protocol.SAMPLES_PER_STEP % protocol.RATE, 0, pitch)
        self.assertEqual(protocol.PITCHES, tuple(range(9000, 16501, 500)))

    def test_every_pilot_pitch_is_a_whole_number_of_cycles_per_buffer(self):
        for pitch in protocol.PILOT_PITCHES:
            self.assertEqual(pitch * protocol.PILOT_SAMPLES % protocol.RATE, 0, pitch)


class PilotTests(unittest.TestCase):
    def test_pilot_pitch_runs_from_just_held_to_fully_squeezed(self):
        self.assertEqual(protocol.pilot_pitch(0), 18000)
        self.assertEqual(protocol.pilot_pitch(128), 18750)
        self.assertEqual(protocol.pilot_pitch(255), 19500)
        self.assertEqual(len(protocol.PILOT_PITCHES), 31)


class CRCTests(unittest.TestCase):
    def test_crc16_ccitt_false_check_value(self):
        self.assertEqual(protocol.crc16(b"123456789"), 0x29B1)


if __name__ == "__main__":
    unittest.main()
