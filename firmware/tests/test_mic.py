import unittest

import mic
import protocol


def drain(state):
    messages = []
    while True:
        message = state.next_message()
        if message is None:
            return [protocol.decode_message(m) for m in messages]
        messages.append(message)


def settled():
    state = mic.Mic()
    drain(state)
    return state


class ModeAndSlotTests(unittest.TestCase):
    def test_starts_in_mode_1_slot_1(self):
        state = mic.Mic()
        self.assertEqual((state.mode, state.slot), (1, 1))

    def test_mode_button_cycles_through_four_modes_and_buttons_off(self):
        state = mic.Mic()
        seen = []
        for _ in range(5):
            state.press(protocol.MODE_BUTTON)
            seen.append(state.mode)
        self.assertEqual(seen, [2, 3, 4, 0, 1])

    def test_slot_button_cycles_through_four_slots(self):
        state = mic.Mic()
        seen = []
        for _ in range(4):
            state.press(protocol.SLOT_BUTTON)
            seen.append(state.slot)
        self.assertEqual(seen, [2, 3, 4, 1])

    def test_mode_leds_fill_up_and_buttons_off_lights_none(self):
        state = mic.Mic()
        state.mode = 3
        self.assertEqual(state.red_leds(), (True, True, True, False))
        state.mode = 0
        self.assertEqual(state.red_leds(), (False, False, False, False))

    def test_slot_leds_fill_up(self):
        state = mic.Mic()
        state.slot = 2
        self.assertEqual(state.white_leds(), (True, True, False, False))


class MessageTests(unittest.TestCase):
    def test_sends_its_state_after_starting(self):
        kinds = [m["kind"] for m in drain(mic.Mic())]
        self.assertEqual(kinds, [protocol.STATE] * mic.STATE_REPEATS)

    def test_says_nothing_while_nothing_changes(self):
        self.assertIsNone(settled().next_message())

    def test_execute_goes_out_twice_with_its_mode_and_slot(self):
        state = settled()
        state.press(protocol.SLOT_BUTTON)
        state.release(protocol.SLOT_BUTTON)
        drain(state)
        state.press(protocol.EXECUTE_BUTTON)
        state.press(protocol.MODE_BUTTON)  # changing mode right after doesn't change the Execute
        messages = drain(state)
        executes = [m for m in messages
                    if m["kind"] == protocol.PRESS and m["control"] == protocol.EXECUTE_BUTTON]
        self.assertEqual(len(executes), 2)
        self.assertEqual(executes[0], executes[1])
        self.assertEqual((executes[0]["mode"], executes[0]["slot"]), (1, 2))
        self.assertTrue(executes[0]["switches"] & protocol.EXECUTE_DOWN)

    def test_each_event_gets_a_new_number(self):
        state = settled()
        state.press(protocol.EXECUTE_BUTTON)
        state.release(protocol.EXECUTE_BUTTON)
        messages = drain(state)
        press, release = messages[0], messages[2]
        self.assertEqual(release["kind"], protocol.RELEASE)
        self.assertEqual(release["number"], (press["number"] + 1) % 16)
        self.assertFalse(release["switches"] & protocol.EXECUTE_DOWN)

    def test_state_follows_events(self):
        state = settled()
        state.press(protocol.EXECUTE_BUTTON)
        kinds = [m["kind"] for m in drain(state)]
        self.assertEqual(kinds, [protocol.PRESS] * mic.EVENT_COPIES
                         + [protocol.STATE] * mic.STATE_REPEATS)

    def test_queue_keeps_the_newest_messages(self):
        state = settled()
        for _ in range(10):
            state.press(protocol.SLOT_BUTTON)
            state.release(protocol.SLOT_BUTTON)
        messages = drain(state)
        events = [m for m in messages if m["kind"] != protocol.STATE]
        self.assertEqual(len(events), mic.QUEUE_LIMIT)
        self.assertEqual(events[-1]["kind"], protocol.RELEASE)
        self.assertEqual(messages[-1]["slot"], state.slot)

    def test_holding_and_releasing_the_handle_send_the_state(self):
        state = settled()
        state.set_handle(True)
        self.assertTrue(state.held)
        messages = drain(state)
        self.assertEqual(len(messages), mic.STATE_REPEATS)
        self.assertTrue(messages[0]["switches"] & protocol.HELD)
        state.set_handle(True)
        self.assertEqual(drain(state), [])
        state.set_handle(False)
        self.assertFalse(drain(state)[0]["switches"] & protocol.HELD)


class ReadingTests(unittest.TestCase):
    def test_position_runs_from_released_to_the_end_of_travel(self):
        self.assertEqual(mic.position_from_raw(31900, 31900, 2520), 0)
        self.assertEqual(mic.position_from_raw(30640, 31900, 2520), 127)
        self.assertEqual(mic.position_from_raw(29380, 31900, 2520), 255)
        self.assertEqual(mic.position_from_raw(40000, 31900, 2520), 0)
        self.assertEqual(mic.position_from_raw(20000, 31900, 2520), 255)

    def test_small_position_noise_sends_nothing(self):
        state = settled()
        state.set_position(mic.POSITION_REST - 20)  # about 2 of 255
        self.assertEqual(drain(state), [])

    def wobble(self, center, count=2000):
        # As in the diagnostic log: the sensor wobbles by about 18 of 255, here up to 90 counts
        # either way, every loop.
        values = []
        seed = 7
        for _ in range(count):
            seed = (seed * 1103515245 + 12345) % 2 ** 31
            values.append(center + seed % 181 - 90)
        return values

    def test_a_released_handle_sends_nothing_however_the_sensor_wobbles(self):
        state = settled()
        for raw in self.wobble(mic.POSITION_REST - 500):
            state.set_position(raw)
        self.assertEqual(drain(state), [])
        self.assertEqual(state.position, 0)

    def test_a_held_handle_sends_few_messages_while_the_sensor_wobbles(self):
        state = settled()
        state.set_handle(True)
        drain(state)
        for raw in self.wobble((mic.POSITION_REST + mic.POSITION_FULL) // 2):
            state.set_position(raw)
            drain(state)
        sent = 0
        for raw in self.wobble((mic.POSITION_REST + mic.POSITION_FULL) // 2, 500):
            state.set_position(raw)
            sent += len(drain(state))
        self.assertLessEqual(sent, mic.STATE_REPEATS)

    def test_position_change_sends_the_state(self):
        state = settled()
        state.set_handle(True)
        drain(state)
        for _ in range(300):
            state.set_position((mic.POSITION_REST + mic.POSITION_FULL) // 2)
        messages = drain(state)
        self.assertEqual(messages[-1]["position"], 127)

    def test_releasing_the_handle_sets_the_position_to_0(self):
        state = settled()
        state.set_handle(True)
        for _ in range(300):
            state.set_position(mic.POSITION_FULL)
        self.assertEqual(state.position, 255)
        state.set_handle(False)
        state.set_position(mic.POSITION_FULL)
        self.assertEqual(state.position, 0)
        self.assertEqual(drain(state)[-1]["position"], 0)

    def test_the_position_counts_from_where_the_released_handle_rests(self):
        # This mic rests near 31900, well below the board file's 32370.
        state = settled()
        state.set_position(31900)
        state.set_handle(True)
        for _ in range(300):
            state.set_position(31900 - 20)
        self.assertEqual(state.position, 0)
        for _ in range(300):
            state.set_position(31900 - 1260)
        self.assertAlmostEqual(state.position, 127, delta=mic.POSITION_DEADBAND)

    def test_the_rest_position_holds_while_the_released_sensor_wobbles(self):
        state = settled()
        for raw in self.wobble(31900):
            state.set_position(raw)
        state.set_handle(True)
        for _ in range(300):
            state.set_position(31900 - 20)
        self.assertEqual(state.position, 0)

    def test_squeezing_further_than_expected_widens_the_range(self):
        state = settled()
        state.set_position(31900)
        state.set_handle(True)
        for _ in range(300):
            state.set_position(31900 - 3000)
        self.assertEqual(state.position, 255)
        state.set_handle(False)
        state.set_position(31900)
        state.set_handle(True)
        for _ in range(300):
            state.set_position(31900 - 1500)
        self.assertAlmostEqual(state.position, 127, delta=mic.POSITION_DEADBAND)

    def test_knob_reports_whether_the_level_changed(self):
        state = settled()
        self.assertFalse(state.set_knob(256))
        self.assertTrue(state.set_knob(65535))
        self.assertEqual(drain(state)[0]["knob"], 255)

    def test_knob_sets_the_voice_level(self):
        self.assertEqual(mic.voice_level(0), 0.0)
        self.assertAlmostEqual(mic.voice_level(255), 1.0)
        self.assertAlmostEqual(mic.voice_level(255), 1.0)
        # The knob at 120 made the voice -21 dB with the old curve, too quiet to dictate.
        self.assertGreater(mic.voice_level(120), 10 ** (-7 / 20))
        self.assertLess(mic.voice_level(60), mic.voice_level(120))


if __name__ == "__main__":
    unittest.main()
