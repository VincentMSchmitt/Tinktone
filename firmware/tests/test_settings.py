import unittest

import animations
import mic
import protocol
import settings


def talk(port, text):
    """The replies to `text`, sent as bytes."""
    return port.feed(text.encode())


class RequestTests(unittest.TestCase):
    def setUp(self):
        self.settings = settings.Settings(None)

    def test_hello_names_the_firmware_and_its_protocol(self):
        self.assertEqual(talk(self.settings, "hello\n"), [
            "ok tinktone %s protocol=%d" % (protocol.FIRMWARE_VERSION, protocol.PROTOCOL_VERSION)
        ])

    def test_get_reports_the_sleep_time_in_seconds(self):
        self.assertEqual(talk(self.settings, "get\n"), ["ok sleep_after_s=300"])

    def test_a_request_is_answered_only_once_its_line_ends(self):
        self.assertEqual(talk(self.settings, "he"), [])
        self.assertEqual(talk(self.settings, "llo\r\n")[0][:11], "ok tinktone")

    def test_several_requests_in_one_read_are_each_answered(self):
        self.assertEqual(len(talk(self.settings, "get\nget\nhello\n")), 3)

    def test_empty_lines_are_not_requests(self):
        self.assertEqual(talk(self.settings, "\n\r\n  \n"), [])

    def test_unknown_requests_are_refused(self):
        self.assertEqual(talk(self.settings, "reboot\n"), ["error unknown"])
        self.assertEqual(talk(self.settings, "set knob 3\n"), ["error unknown"])
        self.assertEqual(talk(self.settings, "set sleep_after_s\n"), ["error unknown"])

    def test_a_line_that_is_too_long_is_refused_and_the_next_one_works(self):
        self.assertEqual(talk(self.settings, "x" * 200 + "\nget\n"),
                         ["error too long", "ok sleep_after_s=300"])

    def test_bytes_that_are_not_text_are_refused_without_a_crash(self):
        self.assertEqual(self.settings.feed(b"\xff\xfe\x00get\n"), ["error not text"])
        self.assertEqual(self.settings.feed(b"\x80\n"), ["error not text"])
        self.assertEqual(talk(self.settings, "get\n"), ["ok sleep_after_s=300"])


class UpdateRequestTests(unittest.TestCase):
    """The requests Tinktone sends while it copies new firmware onto the mic disk."""

    def setUp(self):
        self.settings = settings.Settings(None)

    def test_each_update_request_is_answered_and_left_for_code_py(self):
        for line, reply, request in (("pause", "ok paused", "pause"),
                                     ("reload", "ok reloading", "reload"),
                                     ("switch off", "ok switching off", "switch off")):
            self.assertEqual(talk(self.settings, line + "\n"), [reply])
            self.assertEqual(self.settings.take_request(), request)
            self.assertIsNone(self.settings.take_request())

    def test_nothing_is_left_for_code_py_after_other_requests(self):
        talk(self.settings, "hello\nget\nswitch\n")
        self.assertIsNone(self.settings.take_request())


class PauseTests(unittest.TestCase):
    def test_a_pause_ends_by_itself_after_its_time(self):
        pause = settings.Pause()
        self.assertFalse(pause.over(0))
        pause.start(1000)
        self.assertFalse(pause.over(1000 + settings.PAUSE_MS - 1))
        self.assertTrue(pause.over(1000 + settings.PAUSE_MS))
        self.assertFalse(pause.over(1000 + settings.PAUSE_MS + 1))

    def test_pausing_again_starts_the_time_again(self):
        pause = settings.Pause()
        pause.start(0)
        pause.start(50000)
        self.assertFalse(pause.over(settings.PAUSE_MS))
        self.assertTrue(pause.over(50000 + settings.PAUSE_MS))


class SetTests(unittest.TestCase):
    def setUp(self):
        self.settings = settings.Settings(None)

    def test_a_new_sleep_time_applies_at_once_and_is_answered_once_saved(self):
        self.assertEqual(talk(self.settings, "set sleep_after_s 600\n"), [])
        self.assertEqual(self.settings.sleep_after_s, 600)
        self.assertTrue(self.settings.unsaved)
        self.assertEqual(self.settings.saved(), ["ok sleep_after_s=600"])
        self.assertFalse(self.settings.unsaved)

    def test_the_same_sleep_time_again_is_answered_at_once_without_saving(self):
        self.assertEqual(talk(self.settings, "set sleep_after_s 300\n"), ["ok sleep_after_s=300"])
        self.assertFalse(self.settings.unsaved)

    def test_changing_back_before_saving_needs_no_save(self):
        talk(self.settings, "set sleep_after_s 600\n")
        self.assertEqual(talk(self.settings, "set sleep_after_s 300\n"),
                         ["ok sleep_after_s=300", "ok sleep_after_s=300"])
        self.assertFalse(self.settings.unsaved)

    def test_every_waiting_request_is_answered_with_what_was_saved(self):
        talk(self.settings, "set sleep_after_s 600\n")
        talk(self.settings, "set sleep_after_s 900\n")
        self.assertEqual(self.settings.saved(), ["ok sleep_after_s=900"] * 2)

    def test_sleep_times_outside_one_minute_to_one_hour_are_refused(self):
        for value in ("59", "3601", "0"):
            self.assertEqual(talk(self.settings, "set sleep_after_s %s\n" % value),
                             ["error out of range"])
        self.assertEqual(self.settings.sleep_after_s, 300)

    def test_a_sleep_time_that_is_not_a_whole_number_is_refused(self):
        for value in ("abc", "-60", "60.5", "+60"):
            self.assertEqual(talk(self.settings, "set sleep_after_s %s\n" % value),
                             ["error not a number"])

    def test_the_limits_themselves_are_allowed(self):
        self.assertEqual(talk(self.settings, "set sleep_after_s 60\n"), [])
        self.settings.saved()
        self.assertEqual(talk(self.settings, "set sleep_after_s 3600\n"), [])


class AnimationSettingTests(unittest.TestCase):
    def setUp(self):
        self.settings = settings.Settings(None)

    def test_each_animation_is_read_by_its_name(self):
        self.assertEqual(
            talk(self.settings, "get switch_off_animation\nget switch_on_animation\n"),
            ["ok switch_off_animation=band", "ok switch_on_animation=bloom"])

    def test_get_alone_still_answers_with_the_sleep_time_only(self):
        # Tinktone before protocol 4 reads that one line.
        self.assertEqual(talk(self.settings, "get\n"), ["ok sleep_after_s=300"])

    def test_a_new_animation_applies_at_once_and_is_answered_once_saved(self):
        self.assertEqual(talk(self.settings, "set switch_off_animation old_tv\n"), [])
        self.assertEqual(self.settings.switch_off_animation, "old_tv")
        self.assertEqual(self.settings.switch_on_animation, "bloom")
        self.assertEqual(self.settings.saved(), ["ok switch_off_animation=old_tv"])
        self.assertFalse(self.settings.unsaved)

    def test_sets_of_different_settings_are_each_answered(self):
        talk(self.settings, "set switch_on_animation none\nset sleep_after_s 600\n")
        self.assertEqual(self.settings.saved(),
                         ["ok switch_on_animation=none", "ok sleep_after_s=600"])

    def test_every_animation_can_be_set(self):
        for name in animations.NAMES:
            talk(self.settings, "set switch_on_animation %s\n" % name)
            self.settings.saved()
            self.assertEqual(settings.Settings(self.settings.record()).switch_on_animation, name)

    def test_unknown_animations_and_settings_are_refused(self):
        self.assertEqual(talk(self.settings, "set switch_off_animation disco\n"),
                         ["error not an animation"])
        self.assertEqual(talk(self.settings, "get knob\n"), ["error unknown"])
        self.assertFalse(self.settings.unsaved)


class SaveMomentTests(unittest.TestCase):
    def setUp(self):
        self.moment = settings.SaveMoment()

    def test_a_quiet_mic_may_save_at_once(self):
        self.assertTrue(self.moment.comes(1000, held=False, playing=False))

    def test_a_save_waits_until_the_end_of_the_last_message_is_out(self):
        self.assertFalse(self.moment.comes(1000, held=False, playing=True))
        self.assertFalse(self.moment.comes(1002, held=False, playing=False))
        self.assertFalse(self.moment.comes(1000 + settings.TAIL_MS - 1, held=False, playing=False))
        self.assertTrue(self.moment.comes(1000 + settings.TAIL_MS, held=False, playing=False))

    def test_another_message_starts_the_wait_again(self):
        self.moment.comes(1000, held=False, playing=True)
        self.moment.comes(1100, held=False, playing=True)
        self.assertFalse(self.moment.comes(1000 + settings.TAIL_MS, held=False, playing=False))
        self.assertTrue(self.moment.comes(1100 + settings.TAIL_MS, held=False, playing=False))

    def test_nothing_is_saved_while_the_handle_is_held(self):
        self.assertFalse(self.moment.comes(1000, held=True, playing=False))
        self.assertFalse(self.moment.comes(9000, held=True, playing=False))
        self.assertTrue(self.moment.comes(9000 + settings.TAIL_MS, held=False, playing=False))


class RecordTests(unittest.TestCase):
    def test_blank_memory_means_the_default(self):
        self.assertEqual(settings.Settings(b"\xff" * 16).sleep_after_s,
                         mic.SLEEP_AFTER_MS // 1000)

    def test_a_saved_record_is_read_back(self):
        first = settings.Settings(None)
        talk(first, "set sleep_after_s 900\n")
        first.saved()
        record = first.record() + b"\xff" * 8
        again = settings.Settings(record)
        self.assertEqual(again.sleep_after_s, 900)
        self.assertFalse(again.unsaved)

    def test_a_damaged_record_means_the_default(self):
        changed = settings.Settings(None)
        talk(changed, "set sleep_after_s 900\n")
        record = bytearray(changed.record())
        record[3] ^= 0x01
        self.assertEqual(settings.Settings(bytes(record)).sleep_after_s, 300)

    def test_an_unknown_layout_means_the_default(self):
        record = bytearray(settings.Settings(None).record())
        record[2] = settings.LAYOUT + 1
        self.assertEqual(settings.Settings(bytes(record)).sleep_after_s, 300)

    def test_a_stored_value_out_of_range_means_its_default(self):
        record = self.record(settings.LAYOUT, 0, 10, 99, 2)
        stored = settings.Settings(record)
        self.assertEqual(stored.sleep_after_s, 300)
        self.assertEqual(stored.switch_off_animation, "band")
        self.assertEqual(stored.switch_on_animation, "comet")

    def test_the_sleep_time_from_before_the_animations_is_kept(self):
        # Layout 1, as firmware before 0.3.0 saved it, with the rest of the memory blank.
        stored = settings.Settings(self.record(1, 900 >> 8, 900 & 0xFF) + b"\xff" * 2)
        self.assertEqual(stored.sleep_after_s, 900)
        self.assertEqual(stored.switch_off_animation, "band")
        self.assertEqual(stored.switch_on_animation, "bloom")
        self.assertFalse(stored.unsaved)

    def record(self, *values):
        body = settings.MAGIC + bytes(values)
        check = protocol.crc16(body)
        return body + bytes((check >> 8, check & 0xFF))

    def test_the_record_fits_its_reserved_size(self):
        self.assertEqual(len(settings.Settings(None).record()), settings.RECORD_BYTES)


if __name__ == "__main__":
    unittest.main()
