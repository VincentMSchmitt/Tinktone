# Tinktone's firmware for the EP-2350 mic, on CircuitPython 11 (ADR 8, ADR 10).
#
# It replaces the stock voice effects and sound playback. Over the line-out at 48 kHz:
# - the voice while the handle is held, low-passed below the data band, at the knob's level;
# - a pilot tone while the handle is held, its pitch saying how far it is squeezed;
# - messages in 72 ms frames of 16 pitches with every press, the handle and the knob
#   (protocol.py, mic.py).
# The mode and slot LEDs fill up as on the stock mic, and play an animation when the mic switches
# on and off (animations.py).
# Unused for its sleep time, the mic says so and switches itself off, unless a computer is
# connected over USB. Fully squeezing the handle switches it on again.
# Over USB, Tinktone reads and changes the settings on the settings port that boot.py opens
# (settings.py); the mic keeps them in the chip's non-volatile memory.
# While Tinktone copies new firmware onto the mic disk, the mic pauses CircuitPython's reload,
# then reloads, or, for a new boot.py, plays its animation for switching off and resets.
#
# Pins, codec setup and startup order follow Adafruit's EP-2350 demo (MIT, Tim Cocks). Needs
# boot.py, protocol.py, mic.py, animations.py and settings.py next to this file, and
# lib/adafruit_nau88l21.py and lib/adafruit_register/.

import array
import math
import time

import analogio
import audiobusio
import audiocore
import audiofilters
import audioi2sin
import audiomixer
import board
import digitalio
import keypad
import microcontroller
import pwmio
import rp2pio
import supervisor
import synthio
import usb_cdc

import adafruit_nau88l21
import animations
import mic as mic_state
import protocol
import settings as mic_settings

# A pause never outlives a restart of code.py (settings.Pause).
supervisor.runtime.autoreload = True

RATE = protocol.RATE
# Levels and filter as measured on the branch spike/high-band-data (robust-link).
DATA_AMPLITUDE = 1900
PILOT_AMPLITUDE = 1500
VOICE_LOWPASS_HZ = 7000
VOICE_LOWPASS_STAGES = 4
MIC_GAIN = 14
HPF_HZ = 120
# The data and the pilot ride on the DAC, so its volume stays fixed; the knob sets the voice
# in the mixer. Full output overdrives a typical USB adapter's input.
DAC_VOLUME_DB = -10
LOOP_SLEEP = 0.002


def tone(frequency, amplitude, length):
    cycles = frequency * length // RATE
    return array.array(
        "h", [int(amplitude * math.sin(2 * math.pi * cycles * i / length)) for i in range(length)]
    )


# One 2 ms step for each data pitch, a whole number of cycles each, so the phase never jumps.
STEPS = [tone(f, DATA_AMPLITUDE, protocol.SAMPLES_PER_STEP) for f in protocol.PITCHES]
# Two frame buffers made once and filled in place: CircuitPython keeps up at 48 kHz only when
# sending allocates no sample memory.
FRAME_SAMPLES = protocol.FRAME_STEPS * protocol.SAMPLES_PER_STEP
buffers = [array.array("h", [0] * FRAME_SAMPLES) for _ in range(2)]
views = [memoryview(b) for b in buffers]
samples = [audiocore.RawSample(b, channel_count=1, sample_rate=RATE) for b in buffers]


def fill(which, message):
    view = views[which]
    at = 0
    for step in protocol.frame_steps(message):
        view[at:at + protocol.SAMPLES_PER_STEP] = STEPS[step]
        at += protocol.SAMPLES_PER_STEP
    return samples[which]


# I2SOut first (it starts the bit clock), then the codec, then the mic, which follows the clock.
i2s = audiobusio.I2SOut(board.I2S_BIT_CLOCK, board.I2S_WS, board.I2S_DOUT)
codec = adafruit_nau88l21.NAU88L21(board.I2C())
codec.configure_clocks()
codec.headphone_output = True
codec.headphone_volume = 0
codec.configure_microphone_input(gain_db=MIC_GAIN)
codec.adc_volume = 0
codec.configure_adc_highpass(frequency=HPF_HZ, sample_rate=RATE)
mic_in = audioi2sin.I2SIn(
    board.I2S_BIT_CLOCK,
    board.I2S_WS,
    board.I2S_DIN,
    sample_rate=RATE,
    bit_depth=16,
    mono=True,
    external_clock=True,
)

# Voice 0: mic. Voice 1: pilot. Voice 2: data frames.
VOICE, PILOT, DATA = 0, 1, 2
mixer = audiomixer.Mixer(
    voice_count=3,
    buffer_size=2048,
    channel_count=1,
    bits_per_sample=16,
    samples_signed=True,
    sample_rate=RATE,
)
i2s.play(mixer, loop=True)
# The pilot's pitch says the handle position: one looped 20 ms sound for each pitch.
pilots = {
    f: audiocore.RawSample(tone(f, PILOT_AMPLITUDE, protocol.PILOT_SAMPLES), channel_count=1,
                           sample_rate=RATE)
    for f in protocol.PILOT_PITCHES
}
pilot_pitch = protocol.PILOT_PITCHES[0]
mixer.voice[PILOT].play(pilots[pilot_pitch], loop=True)
mixer.voice[PILOT].level = 0.0
mixer.voice[VOICE].level = 0.0
lowpass = audiofilters.Filter(
    filter=tuple(
        synthio.Biquad(synthio.FilterMode.LOW_PASS, frequency=VOICE_LOWPASS_HZ)
        for _ in range(VOICE_LOWPASS_STAGES)
    ),
    mix=1.0,
    buffer_size=2048,
    sample_rate=RATE,
    bits_per_sample=16,
    samples_signed=True,
    channel_count=1,
)
# Wired from the output back to the mic, and the mic last: playing it re-syncs it to the clock.
mixer.voice[VOICE].play(lowpass, loop=True)
lowpass.play(mic_in)

# Top: Mode, middle: Slot, bottom: Execute. Switches to ground: pressed reads False.
keys = keypad.Keys(
    (board.BUTTON_TOP, board.BUTTON_MIDDLE, board.BUTTON_BOTTOM),
    value_when_pressed=False,
    pull=True,
)
CONTROLS = (protocol.MODE_BUTTON, protocol.SLOT_BUTTON, protocol.EXECUTE_BUTTON)


def switch(pin):
    io = digitalio.DigitalInOut(pin)
    io.switch_to_input(pull=digitalio.Pull.UP)
    return io


# The handle is held when the board's HANDLE_OUT pin (GP20) reads True: that switch closes to
# ground while the handle is released. GP19 (fully squeezed) isn't read yet.
handle_switch = switch(board.HANDLE_OUT)


def read_handle(state):
    state.set_handle(handle_switch.value)
position = analogio.AnalogIn(board.HANDLE_POSITION)
knob = analogio.AnalogIn(board.VOLUME)


# The mode LEDs, then the slot LEDs, each from the top.
LED_PINS = (board.LED_RED1, board.LED_RED2, board.LED_RED3, board.LED_RED4,
            board.LED_WHITE1, board.LED_WHITE2, board.LED_WHITE3, board.LED_WHITE4)
# The top white LED shares its PWM channel with the top red one, so a PIO state machine dims it: it
# puts out the bits of a pattern in memory, one period of light 200 times a second, over and over.
TOP_WHITE = 4
PATTERN_WORDS = 8
PATTERN_HZ = PATTERN_WORDS * 32 * 200
# "out pins, 1" in PIO machine code.
PUT_OUT_BITS = array.array("H", [0x6001])
# An animation changes the LEDs this often, in milliseconds.
ANIMATION_STEP_MS = 20


class Leds:
    """The mode and slot LEDs: on or off, or dimmed while an animation plays."""

    def __init__(self):
        self._animation = None
        self._started = 0
        self._stepped = 0
        self._pattern = array.array("I", [0] * PATTERN_WORDS)
        self._dimmers = []
        self._switch_outputs()

    def _switch_outputs(self):
        self._switches = [digitalio.DigitalInOut(pin) for pin in LED_PINS]
        for led in self._switches:
            led.switch_to_output(value=False)

    def show(self, state):
        """Shows the mode and the slot. Ends an animation that plays."""
        self.stop()
        for led, on in zip(self._switches, state.red_leds() + state.white_leds()):
            led.value = on

    def show_dark(self):
        """Switches all LEDs off. Ends an animation that plays."""
        self.stop()
        for led in self._switches:
            led.value = False

    def start(self, animation):
        """Starts an animation from the dark; step() keeps it going."""
        self.stop()
        if animation == "none":
            return
        for led in self._switches:
            led.deinit()
        self._switches = []
        for i, pin in enumerate(LED_PINS):
            if i == TOP_WHITE:
                animations.set_pattern(self._pattern, 0.0)
                led = rp2pio.StateMachine(PUT_OUT_BITS, frequency=PATTERN_HZ, first_out_pin=pin,
                                          auto_pull=True)
                led.background_write(loop=self._pattern)
            else:
                led = pwmio.PWMOut(pin, frequency=1000)
            self._dimmers.append(led)
        self._animation = animation
        self._started = self._stepped = now_ms()

    def step(self):
        """Moves the animation on. False once it is over, or when none plays."""
        if self._animation is None:
            return False
        now = now_ms()
        if now - self._started >= animations.length_ms(self._animation):
            self.stop()
            return False
        if now - self._stepped >= ANIMATION_STEP_MS:
            self._stepped = now
            levels = animations.levels(self._animation, now - self._started)
            for i, led in enumerate(self._dimmers):
                if i == TOP_WHITE:
                    animations.set_pattern(self._pattern, levels[i])
                else:
                    led.duty_cycle = animations.duty(levels[i])
        return True

    @property
    def playing(self):
        return self._animation is not None

    def stop(self):
        """Ends the animation: all LEDs are dark."""
        if self._animation is None:
            return
        self._animation = None
        for led in self._dimmers:
            led.deinit()
        self._dimmers = []
        self._switch_outputs()


leds = Leds()


def now_ms():
    return time.monotonic_ns() // 1000000


def apply_voice(state):
    held = state.held
    mixer.voice[VOICE].level = mic_state.voice_level(state.knob) if held else 0.0
    mixer.voice[PILOT].level = 1.0 if held else 0.0


def send(message):
    global which
    mixer.voice[DATA].play(fill(which, message))
    which = 1 - which


def say_sleep(state):
    """Tells Tinktone, over the line-out, that the mic is going to sleep."""
    state.sleep()
    message = state.next_message()
    while message is not None:
        while mixer.voice[DATA].playing:
            time.sleep(LOOP_SLEEP)
        send(message)
        message = state.next_message()
    while mixer.voice[DATA].playing:
        time.sleep(LOOP_SLEEP)
    # The mixer and the codec still hold the end of the last frame.
    time.sleep(mic_settings.TAIL_MS / 1000)


def play_until_used(animation):
    """Plays an animation to its end and returns True. When a button is pressed or the handle
    squeezed meanwhile, it stops at once and returns False; the press waits for the main loop."""
    leds.start(animation)
    while True:
        if keys.events or handle_switch.value:
            leds.stop()
            return False
        if not leds.step():
            return True
        time.sleep(LOOP_SLEEP)


def switch_off(state):
    """Says that the mic is going to sleep, plays its animation, then lets go of the power. Fully
    squeezing the handle switches the mic on again, and code.py starts from the top. Used before
    the animation is over, the mic stays on."""
    say_sleep(state)
    leds.show_dark()
    if not play_until_used(prefs.switch_off_animation):
        state.wake()
        leds.show(state)
        return
    # CircuitPython holds POWER_HOLD high from the start without claiming the pin. Low lets go.
    power = digitalio.DigitalInOut(board.POWER_HOLD)
    power.switch_to_output(value=False)
    time.sleep(1.0)
    # Still running: something else powers the mic, such as a handle kept fully squeezed. Hold
    # the power again (CircuitPython does, when the pin is given back) and carry on.
    power.switch_to_output(value=True)
    power.deinit()
    state.wake()
    leds.show(state)


def act(request, state):
    """Does what Tinktone asked for while it copies firmware onto the mic disk."""
    if request == "pause":
        supervisor.runtime.autoreload = False
        pause.start(now_ms())
    elif request == "reload":
        # Reload stays as it is across a reload: on, so that should the new code.py fail before
        # it starts, the old files that Tinktone puts back still restart it.
        supervisor.runtime.autoreload = True
        port.flush()
        supervisor.reload()
    elif request == "switch off":
        port.flush()
        # A new boot.py runs only at power-on, and a reset switches this mic off: fully
        # squeezing the handle switches it on again.
        say_sleep(state)
        leds.show_dark()
        leds.start(prefs.switch_off_animation)
        while leds.step():
            time.sleep(LOOP_SLEEP)
        microcontroller.reset()


# The chip's non-volatile memory: 4 KB on the EP-2350 (measured on spike/mic-settings). Saving
# erases a flash sector and stalls everything for about 40 ms, so code.py saves only while the
# handle is released, when the voice and the pilot are muted, and once the last frame is out
# (settings.SaveMoment).
NVM = microcontroller.nvm
# The settings port, or None without boot.py. Reads and writes never wait.
port = usb_cdc.data
if port is not None:
    port.timeout = 0
    port.write_timeout = 0


def reply(lines):
    for line in lines:
        port.write((line + "\n").encode())


which = 0
state = mic_state.Mic()
prefs = mic_settings.Settings(NVM[0:mic_settings.RECORD_BYTES])
pause = mic_settings.Pause()
save_moment = mic_settings.SaveMoment()
state.sleep_after_ms = prefs.sleep_after_s * 1000
state.set_knob(knob.value)
# The handle first, so a handle held at power-on doesn't teach the wrong rest position.
read_handle(state)
state.set_position(position.value, now_ms())
codec.dac_soft_mute = False
codec.dac_volume = DAC_VOLUME_DB
apply_voice(state)
# Only when the mic was switched on, not when its code restarts after a firmware update. The main
# loop plays it, so the mic works from the first moment.
if supervisor.runtime.run_reason == supervisor.RunReason.STARTUP:
    leds.start(prefs.switch_on_animation)
if not leds.playing:
    leds.show(state)
print("tinktone firmware %s, protocol %d: sleep after %d s, settings port %s, ready %.1f s after "
      "power-on" % (protocol.FIRMWARE_VERSION, protocol.PROTOCOL_VERSION, prefs.sleep_after_s,
                    "on" if port is not None else "off (no boot.py)", time.monotonic()))

while True:
    shown = (state.mode, state.slot)
    used = False
    event = keys.events.get()
    while event is not None:
        control = CONTROLS[event.key_number]
        if event.pressed:
            used = True
            state.press(control)
        else:
            state.release(control)
        event = keys.events.get()
    was_held = state.held
    read_handle(state)
    # A press or a new squeeze ends the animation. The squeeze that switched the mic on doesn't:
    # the handle was held from the start.
    if leds.playing and (used or (state.held and not was_held) or not leds.step()):
        leds.show(state)
    elif (state.mode, state.slot) != shown:
        leds.show(state)

    # Reading .overflow clears it. It trips when the audio can't keep up at 48 kHz.
    overflowed = mic_in.overflow
    if overflowed:
        print("overflow")
    if mic_state.listens_again(was_held, state.held, overflowed):
        # Playing the microphone input re-syncs it to the clock.
        lowpass.play(mic_in)
    knob_moved = state.set_knob(knob.value)
    if state.held != was_held or knob_moved:
        apply_voice(state)
    state.set_position(position.value, now_ms())
    if state.held and state.pilot_pitch != pilot_pitch:
        pilot_pitch = state.pilot_pitch
        mixer.voice[PILOT].play(pilots[pilot_pitch], loop=True)

    if not mixer.voice[DATA].playing:
        message = state.next_message()
        if message is not None:
            send(message)

    if port is not None and port.in_waiting:
        reply(prefs.feed(port.read(port.in_waiting)))
        state.sleep_after_ms = prefs.sleep_after_s * 1000
        act(prefs.take_request(), state)
    if pause.over(now_ms()):
        supervisor.runtime.autoreload = True
    may_save = save_moment.comes(now_ms(), state.held, mixer.voice[DATA].playing)
    if prefs.unsaved and may_save:
        NVM[0:mic_settings.RECORD_BYTES] = prefs.record()
        reply(prefs.saved())

    # A computer on USB counts as use: the mic disk and the serial console stay.
    if supervisor.runtime.usb_connected:
        state.used()
    if state.sleep_due(now_ms()):
        switch_off(state)

    time.sleep(LOOP_SLEEP)
