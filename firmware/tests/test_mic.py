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
    def test_says_it_woke_up_after_starting_then_sends_its_state(self):
        messages = drain(mic.Mic())
        self.assertEqual([m["kind"] for m in messages],
                         [protocol.WAKE] * mic.EVENT_COPIES + [protocol.STATE] * mic.STATE_REPEATS)
        self.assertEqual(messages[0]["control"], protocol.PROTOCOL_VERSION)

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
        press = messages[0]
        release = next(m for m in messages if m["kind"] == protocol.RELEASE)
        self.assertEqual(release["number"], (press["number"] + 1) % 16)
        self.assertFalse(release["switches"] & protocol.EXECUTE_DOWN)

    def test_state_follows_events(self):
        state = settled()
        state.press(protocol.EXECUTE_BUTTON)
        kinds = [m["kind"] for m in drain(state)]
        self.assertEqual(kinds, [protocol.PRESS] * mic.EVENT_COPIES
                         + [protocol.STATE] * mic.STATE_REPEATS)

    def test_a_new_event_goes_out_before_older_copies(self):
        # Mode pressed twice in quick succession: the second press needn't wait for the copies.
        state = settled()
        state.press(protocol.MODE_BUTTON)
        state.release(protocol.MODE_BUTTON)
        state.press(protocol.MODE_BUTTON)
        events = [(m["kind"], m["number"]) for m in drain(state) if m["kind"] != protocol.STATE]
        self.assertEqual([kind for kind, _ in events],
                         [protocol.PRESS, protocol.RELEASE, protocol.PRESS] * 2)
        self.assertEqual(events[3:], events[:3])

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


REST = 31900  # where this mic's released handle rests
FULL = REST - (mic.POSITION_REST - mic.POSITION_FULL)  # fully squeezed, by the board file's span


def wobble(center, count=2000):
    # As in the diagnostic log: the sensor wobbles by about 18 of 255, here up to 90 counts
    # either way, every reading.
    values = []
    seed = 7
    for _ in range(count):
        seed = (seed * 1103515245 + 12345) % 2 ** 31
        values.append(center + seed % 181 - 90)
    return values


class Clock:
    """Feeds readings to the mic as its loop would, every `every` ms."""

    def __init__(self, state, every=2):
        self.state, self.every, self.now = state, every, 0

    def read(self, raw, ms=None):
        for value in raw if isinstance(raw, list) else [raw] * (ms // self.every):
            self.now += self.every
            self.state.set_position(value, self.now)


def resting(every=2):
    """A settled mic that has learned where its released handle rests, and its clock."""
    state = settled()
    clock = Clock(state, every)
    clock.read(REST, 200)
    return state, clock


class ReadingTests(unittest.TestCase):
    def test_position_runs_from_released_to_the_end_of_travel(self):
        self.assertEqual(mic.position_from_raw(31900, 31900, 2520), 0)
        self.assertEqual(mic.position_from_raw(30640, 31900, 2520), 128)
        self.assertEqual(mic.position_from_raw(30900, 31900, 2520), 101)
        self.assertEqual(mic.position_from_raw(29380, 31900, 2520), 255)
        self.assertEqual(mic.position_from_raw(40000, 31900, 2520), 0)
        self.assertEqual(mic.position_from_raw(20000, 31900, 2520), 255)

    def test_the_pilot_plays_only_while_the_handle_is_held(self):
        state, _ = resting()
        self.assertIsNone(state.pilot_pitch)
        state.set_handle(True)
        self.assertEqual(state.pilot_pitch, 18000)
        state.set_handle(False)
        self.assertIsNone(state.pilot_pitch)

    def test_the_pilot_pitch_follows_the_squeeze(self):
        state, clock = resting()
        state.set_handle(True)
        clock.read(REST - 20, 200)
        self.assertEqual(state.pilot_pitch, 18000)
        clock.read(FULL, 200)
        self.assertEqual(state.pilot_pitch, 19500)
        clock.read((REST + FULL) // 2, 200)
        self.assertEqual(state.pilot_pitch, 18750)

    def test_moving_the_held_handle_sends_nothing(self):
        state, clock = resting()
        state.set_handle(True)
        drain(state)
        clock.read(FULL, 200)
        clock.read((REST + FULL) // 2, 200)
        self.assertEqual(drain(state), [])

    def test_messages_carry_the_position(self):
        state, clock = resting()
        state.set_handle(True)
        clock.read(FULL, 200)
        state.press(protocol.SLOT_BUTTON)
        self.assertEqual(drain(state)[0]["position"], 255)

    def test_a_squeeze_reaches_the_pilot_in_time_however_often_the_mic_reads(self):
        for every in (1, 3, 10):
            state, clock = resting(every)
            state.set_handle(True)
            clock.read(FULL, 30)
            self.assertLess(state.pilot_pitch, 19500, every)
            clock.read(FULL, 120)
            self.assertEqual(state.pilot_pitch, 19500, every)

    def test_a_held_handle_keeps_its_pilot_pitch_while_the_sensor_wobbles(self):
        state, clock = resting(3)
        state.set_handle(True)
        clock.read((REST + FULL) // 2, 300)
        pitches = []
        for raw in wobble((REST + FULL) // 2):
            clock.read([raw])
            if not pitches or pitches[-1] != state.pilot_pitch:
                pitches.append(state.pilot_pitch)
        self.assertEqual(pitches, [18750])

    def test_a_released_handle_sends_nothing_however_the_sensor_wobbles(self):
        state = settled()
        Clock(state).read(wobble(REST - 500))
        self.assertEqual(drain(state), [])
        self.assertEqual(state.position, 0)

    def test_releasing_the_handle_sets_the_position_to_0(self):
        state, clock = resting()
        state.set_handle(True)
        clock.read(FULL, 200)
        self.assertEqual(state.position, 255)
        state.set_handle(False)
        clock.read(FULL, 2)
        self.assertEqual(state.position, 0)
        self.assertEqual(drain(state)[-1]["position"], 0)

    def test_the_position_counts_from_where_the_released_handle_rests(self):
        # This mic rests near 31900, well below the board file's 32370.
        state, clock = resting()
        state.set_handle(True)
        clock.read(REST - 20, 200)
        self.assertEqual(state.position, 2)
        clock.read(REST - 1000, 200)
        self.assertEqual(state.position, 101)

    def test_the_rest_position_holds_while_the_released_sensor_wobbles(self):
        state = settled()
        clock = Clock(state)
        clock.read(wobble(REST))
        state.set_handle(True)
        clock.read(REST - 20, 200)
        self.assertLessEqual(state.position, 3)

    def test_squeezing_further_than_expected_widens_the_range(self):
        state, clock = resting()
        state.set_handle(True)
        clock.read(REST - 3000, 200)
        self.assertEqual(state.position, 255)
        state.set_handle(False)
        clock.read(REST, 200)
        state.set_handle(True)
        clock.read(REST - 1000, 200)
        self.assertEqual(state.position, 85)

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


class ListenAgainTests(unittest.TestCase):
    def test_every_dictation_starts_with_a_fresh_microphone_input(self):
        self.assertTrue(mic.listens_again(was_held=False, held=True, overflowed=False))

    def test_a_held_handle_keeps_the_input_running(self):
        self.assertFalse(mic.listens_again(was_held=True, held=True, overflowed=False))

    def test_letting_go_or_resting_changes_nothing(self):
        self.assertFalse(mic.listens_again(was_held=True, held=False, overflowed=False))
        self.assertFalse(mic.listens_again(was_held=False, held=False, overflowed=False))

    def test_an_overflow_starts_the_input_again_even_while_held(self):
        self.assertTrue(mic.listens_again(was_held=True, held=True, overflowed=True))
        self.assertTrue(mic.listens_again(was_held=False, held=False, overflowed=True))


class SleepTests(unittest.TestCase):
    def test_sleep_is_due_once_the_mic_went_unused_for_the_time(self):
        state = settled()
        self.assertFalse(state.sleep_due(1000))
        self.assertFalse(state.sleep_due(1000 + mic.SLEEP_AFTER_MS - 1))
        self.assertTrue(state.sleep_due(1000 + mic.SLEEP_AFTER_MS))

    def test_every_use_starts_the_time_again(self):
        uses = [
            lambda s: (s.press(protocol.SLOT_BUTTON), s.release(protocol.SLOT_BUTTON)),
            lambda s: s.set_knob(65535),
            lambda s: s.used(),
        ]
        for use in uses:
            state = settled()
            state.sleep_due(0)
            use(state)
            self.assertFalse(state.sleep_due(mic.SLEEP_AFTER_MS))
            self.assertFalse(state.sleep_due(2 * mic.SLEEP_AFTER_MS - 1))
            self.assertTrue(state.sleep_due(2 * mic.SLEEP_AFTER_MS))

    def test_a_wobbling_knob_is_no_use(self):
        state = settled()
        state.sleep_due(0)
        state.set_knob(256)
        self.assertTrue(state.sleep_due(mic.SLEEP_AFTER_MS))

    def test_sleep_is_never_due_while_the_handle_is_held_or_a_button_is_down(self):
        state = settled()
        state.sleep_due(0)
        state.set_handle(True)
        self.assertFalse(state.sleep_due(3 * mic.SLEEP_AFTER_MS))
        state.set_handle(False)
        self.assertFalse(state.sleep_due(4 * mic.SLEEP_AFTER_MS - 1))
        self.assertTrue(state.sleep_due(4 * mic.SLEEP_AFTER_MS))
        state.press(protocol.EXECUTE_BUTTON)
        self.assertFalse(state.sleep_due(9 * mic.SLEEP_AFTER_MS))

    def test_the_sleep_time_can_change_while_the_mic_runs(self):
        state = settled()
        state.sleep_due(0)
        state.sleep_after_ms = 60 * 1000
        self.assertFalse(state.sleep_due(60 * 1000 - 1))
        self.assertTrue(state.sleep_due(60 * 1000))

    def test_going_to_sleep_goes_out_twice_with_the_protocol_version(self):
        state = settled()
        state.sleep()
        messages = drain(state)
        self.assertEqual([m["kind"] for m in messages[:mic.EVENT_COPIES]],
                         [protocol.SLEEP] * mic.EVENT_COPIES)
        self.assertEqual(messages[0]["control"], protocol.PROTOCOL_VERSION)

    def test_waking_goes_out_and_starts_the_time_again(self):
        state = settled()
        state.sleep_due(0)
        state.sleep()
        state.wake()
        kinds = [m["kind"] for m in drain(state) if m["kind"] != protocol.STATE]
        self.assertEqual(kinds, [protocol.SLEEP, protocol.WAKE] * mic.EVENT_COPIES)
        self.assertFalse(state.sleep_due(mic.SLEEP_AFTER_MS))


class SweepTests(unittest.TestCase):
    """The band of light that runs through the LEDs before the mic resets for a new boot.py:
    the mode LEDs from the top, then the slot LEDs from the top."""

    def test_all_leds_are_dark_at_the_start_and_the_end(self):
        self.assertEqual(mic.sweep_levels(0), [0.0] * 8)
        self.assertEqual(mic.sweep_levels(mic.SWEEP_MS), [0.0] * 8)

    def test_each_led_lights_fully_once_red_from_the_top_then_white_from_the_top(self):
        peaks = []
        for led in range(8):
            levels = [mic.sweep_levels(ms)[led] for ms in range(0, mic.SWEEP_MS + 1, 5)]
            self.assertAlmostEqual(max(levels), 1.0, places=1)
            peaks.append(levels.index(max(levels)))
        self.assertEqual(peaks, sorted(peaks))
        self.assertEqual(len(set(peaks)), 8)

    def test_the_white_leds_are_dark_while_the_band_is_on_the_upper_red_ones(self):
        for ms in range(0, mic.SWEEP_MS // 4, 10):
            self.assertEqual(mic.sweep_levels(ms)[4:], [0.0] * 4)

    def test_the_band_moves_smoothly(self):
        for ms in range(0, mic.SWEEP_MS, 10):
            before, after = mic.sweep_levels(ms), mic.sweep_levels(ms + 10)
            for a, b in zip(before, after):
                self.assertLess(abs(a - b), 0.05)

    def test_brightness_follows_the_eye(self):
        self.assertEqual(mic.duty(0.0), 0)
        self.assertEqual(mic.duty(1.0), 65535)
        self.assertLess(mic.duty(0.5), 65535 // 2)


if __name__ == "__main__":
    unittest.main()
