import json
import unittest

import animation_fixture
import animations


class AnimationTests(unittest.TestCase):
    def test_the_list_only_grows_at_its_end(self):
        # The mic stores an animation as its place in this list.
        self.assertEqual(animations.NAMES[:13], (
            "none", "band", "comet", "there_and_back", "two_bands", "bloom", "old_tv", "breath",
            "heartbeat", "fill_and_drain", "drops", "sparkle", "handover"))

    def test_every_animation_starts_and_ends_dark(self):
        for name in animations.NAMES:
            for ms in (0, animations.length_ms(name), animations.length_ms(name) + 500):
                for level in animations.levels(name, ms):
                    self.assertAlmostEqual(level, 0.0, places=6, msg=name)

    def test_every_animation_lights_every_led_and_stays_in_range(self):
        for name in animations.NAMES[1:]:
            frames = [animations.levels(name, ms) for ms in range(animations.length_ms(name))]
            for led in range(animations.LEDS):
                brightness = [frame[led] for frame in frames]
                self.assertGreater(max(brightness), 0.75, "%s %d" % (name, led))
                self.assertLessEqual(max(brightness), 1.0)
                self.assertGreaterEqual(min(brightness), 0.0)

    def test_no_led_jumps(self):
        for name in animations.NAMES[1:]:
            before = animations.levels(name, 0)
            for ms in range(5, animations.length_ms(name) + 1, 5):
                after = animations.levels(name, ms)
                for a, b in zip(before, after):
                    self.assertLess(abs(a - b), 0.15, "%s at %d ms" % (name, ms))
                before = after

    def test_the_band_runs_through_the_mode_leds_then_the_slot_leds_from_the_top(self):
        frames = [animations.levels("band", ms) for ms in range(0, 2001, 5)]
        peaks = [max(range(len(frames)), key=lambda i: frames[i][led]) for led in range(8)]
        self.assertEqual(peaks, sorted(set(peaks)))

    def test_none_has_no_length(self):
        self.assertEqual(animations.length_ms("none"), 0)

    def test_the_fixture_is_up_to_date(self):
        with open(animation_fixture.OUT) as file:
            self.assertEqual(json.load(file), animation_fixture.fixture(),
                             "Run python3 firmware/tests/animation_fixture.py")


class BrightnessTests(unittest.TestCase):
    def test_brightness_follows_the_eye(self):
        self.assertEqual(animations.duty(0.0), 0)
        self.assertEqual(animations.duty(1.0), 65535)
        self.assertLess(animations.duty(0.5), 65535 // 2)

    def test_a_pattern_is_on_for_the_same_share_as_the_duty_cycle(self):
        words = [0] * 8
        for level in (0.0, 0.2, 0.5, 0.7, 0.9, 1.0):
            animations.set_pattern(words, level)
            on = sum(bin(word).count("1") for word in words)
            self.assertAlmostEqual(on / 256, animations.duty(level) / 65535, delta=1 / 256)

    def test_a_pattern_is_dark_only_for_no_light(self):
        words = [0xFFFFFFFF] * 8
        animations.set_pattern(words, 0.0)
        self.assertEqual(words, [0] * 8)
        animations.set_pattern(words, 0.01)
        self.assertEqual(words, [1] + [0] * 7)

    def test_a_pattern_lights_up_once_a_period(self):
        words = [0] * 8
        animations.set_pattern(words, 0.6)
        bits = "".join("{:032b}".format(word)[::-1] for word in words)
        self.assertEqual(bits.lstrip("1").strip("0"), "")


if __name__ == "__main__":
    unittest.main()
