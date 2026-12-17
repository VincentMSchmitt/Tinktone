# Tinktone's firmware for the EP-2350 "Ting" mic, on CircuitPython 11 (ADR 8, ADR 10).
#
# It replaces the stock voice effects and sound playback. Over the line-out at 48 kHz:
# - the voice while the handle is held, low-passed below the data band, at the knob's level;
# - a pilot tone while the handle is held, its pitch saying how far it is squeezed;
# - messages in 72 ms frames of 16 pitches with every press, the handle and the knob
#   (protocol.py, mic.py).
# The mode and slot LEDs fill up as on the stock mic.
# Unused for mic.SLEEP_AFTER_MS, the mic says so and switches itself off, unless a computer is
# connected over USB. Fully squeezing the handle switches it on again.
#
# Pins, codec setup and startup order follow Adafruit's EP-2350 demo (MIT, Tim Cocks). Needs
# protocol.py and mic.py next to this file, and lib/adafruit_nau88l21.py and lib/adafruit_register/.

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
import supervisor
import synthio

import adafruit_nau88l21
import mic as mic_state
import protocol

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


def outputs(pins):
    leds = []
    for pin in pins:
        led = digitalio.DigitalInOut(pin)
        led.direction = digitalio.Direction.OUTPUT
        leds.append(led)
    return leds


red = outputs((board.LED_RED1, board.LED_RED2, board.LED_RED3, board.LED_RED4))
white = outputs((board.LED_WHITE1, board.LED_WHITE2, board.LED_WHITE3, board.LED_WHITE4))


def show(state):
    for led, on in zip(red, state.red_leds()):
        led.value = on
    for led, on in zip(white, state.white_leds()):
        led.value = on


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


def switch_off(state):
    """Says that the mic is going to sleep, then lets go of the power. Fully squeezing the handle
    switches the mic on again, and code.py starts from the top."""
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
    time.sleep(0.2)
    for led in red + white:
        led.value = False
    # CircuitPython holds POWER_HOLD high from the start without claiming the pin. Low lets go.
    power = digitalio.DigitalInOut(board.POWER_HOLD)
    power.switch_to_output(value=False)
    time.sleep(1.0)
    # Still running: something else powers the mic, such as a handle kept fully squeezed. Hold
    # the power again (CircuitPython does, when the pin is given back) and carry on.
    power.switch_to_output(value=True)
    power.deinit()
    state.wake()
    show(state)


which = 0
state = mic_state.Mic()
state.set_knob(knob.value)
# The handle first, so a handle held at power-on doesn't teach the wrong rest position.
read_handle(state)
state.set_position(position.value, now_ms())
codec.dac_soft_mute = False
codec.dac_volume = DAC_VOLUME_DB
apply_voice(state)
show(state)
print("tinktone firmware %d: %d pitches %d-%d Hz, pilot %d-%d Hz, ready %.1f s after power-on" % (
    protocol.VERSION, len(protocol.PITCHES), protocol.PITCHES[0], protocol.PITCHES[-1],
    protocol.PILOT_PITCHES[0], protocol.PILOT_PITCHES[-1], time.monotonic()))

while True:
    shown = (state.mode, state.slot)
    event = keys.events.get()
    while event is not None:
        control = CONTROLS[event.key_number]
        if event.pressed:
            state.press(control)
        else:
            state.release(control)
        event = keys.events.get()
    if (state.mode, state.slot) != shown:
        show(state)

    was_held = state.held
    read_handle(state)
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

    # A computer on USB counts as use: the mic disk and the serial console stay.
    if supervisor.runtime.usb_connected:
        state.used()
    if state.sleep_due(now_ms()):
        switch_off(state)

    # Reading .overflow clears it. It trips when the audio can't keep up at 48 kHz.
    if mic_in.overflow:
        print("overflow")
    time.sleep(LOOP_SLEEP)
