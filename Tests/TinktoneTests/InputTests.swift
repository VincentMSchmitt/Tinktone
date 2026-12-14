import Testing

@testable import Tinktone

@Suite struct InputTests {
  @Test func listsInputDevices() {
    print("Available input count", Capture.inputs.count)
  }

  @Test func missingDeviceHasNoGain() {
    #expect(InputGain(uid: "Tinktone.missing.test-device") == nil)
  }

  @Test func reportsGainOfEachInput() {
    for input in Capture.inputs {
      let gain = InputGain(uid: input.uniqueID)
      print("Gain readable", gain != nil, "writable", gain?.writable == true)
    }
  }

  @Test func meterMapsRMSOntoSixtyDecibels() {
    #expect(InputMeter.level(rms: 0, previous: 0) == 0)
    #expect(InputMeter.level(rms: 32768, previous: 0) == 1)
    #expect(abs(InputMeter.level(rms: 3276.8, previous: 0) - 2.0 / 3) < 0.001)
  }

  @Test func meterFallsByOneStepAtATime() {
    #expect(InputMeter.level(rms: 0, previous: 1) == 0.9)
  }
}
