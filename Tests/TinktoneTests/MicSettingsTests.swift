import Testing

@testable import Tinktone

@Suite struct MicSettingsTests {
  @Test func helloNamesTheFirmwareAndItsProtocol() {
    #expect(
      MicReply("ok tinktone 0.1.0 protocol=2") == .hello(firmware: "0.1.0", protocolVersion: 2))
  }

  @Test func aSleepTimeIsReadFromGetAndSetReplies() {
    #expect(MicReply("ok sleep_after_s=600") == .sleepAfter(600))
    #expect(MicReply("ok sleep_after_s=600\r") == .sleepAfter(600))
  }

  @Test func errorsKeepTheirReason() {
    #expect(MicReply("error out of range") == .error("out of range"))
    #expect(MicReply("error") == .error(""))
  }

  @Test func anythingElseIsNotAReply() {
    for line in ["", "ok", "ok tinktone", "ok tinktone 0.1.0", "ok sleep_after_s=", "hello",
      "ok other 1.0.0 protocol=2", "ok sleep_after_s=ten"]
    {
      #expect(MicReply(line) == nil, "\(line)")
    }
  }

  @Test func sleepTimesReadAsMinutesOrAnHour() {
    #expect(sleepAfterTitle(60) == "1 minute")
    #expect(sleepAfterTitle(300) == "5 minutes")
    #expect(sleepAfterTitle(3600) == "1 hour")
    #expect(sleepAfterTitle(90) == "90 seconds")
  }

  @Test func theChoicesAreTheListPlusAnyOtherValueTheMicUses() {
    #expect(sleepAfterChoices(current: 300) == [60, 300, 600, 900, 1800, 3600])
    #expect(sleepAfterChoices(current: nil) == [60, 300, 600, 900, 1800, 3600])
    #expect(sleepAfterChoices(current: 420) == [60, 300, 420, 600, 900, 1800, 3600])
  }

  @Test func theNoteSaysWhatIsMissingToChangeTheSleepTime() {
    #expect(micSettingNote(connected: true, protocolVersion: 2) == nil)
    #expect(micSettingNote(connected: false, protocolVersion: nil)
      == "Plug in the mic’s USB cable to change this.")
    #expect(micSettingNote(connected: false, protocolVersion: 2)
      == "Plug in the mic’s USB cable to change this.")
    #expect(micSettingNote(connected: false, protocolVersion: 1)
      == "Update the mic’s firmware to change this.")
  }

  @Test func theControllerFollowsWhatTheMicSays() {
    let model = Controller(settings: ["enabled": false])
    #expect(model.micFirmware == nil && model.micSleepAfter == nil && !model.micConnected)
    model.hearMicPort("ok tinktone 0.1.0 protocol=2")
    #expect(model.micConnected)
    #expect(model.micFirmware == "0.1.0")
    #expect(model.micProtocol == 2)
    model.hearMicPort("ok sleep_after_s=900")
    #expect(model.micSleepAfter == 900)
    model.micPortClosed()
    #expect(!model.micConnected)
    #expect(model.micSleepAfter == 900)
  }

  @Test func aSleepTimeIsShownAsChosenUntilTheMicConfirmsIt() {
    let model = Controller(settings: ["enabled": false])
    model.hearMicPort("ok tinktone 0.1.0 protocol=2")
    model.hearMicPort("ok sleep_after_s=300")
    model.setMicSleepAfter(600)
    #expect(model.micSleepShown == 600)
    #expect(model.micSleepAfter == 300)
    model.hearMicPort("ok sleep_after_s=600")
    #expect(model.micSleepShown == 600)
    #expect(model.micSleepAfter == 600)
  }

  @Test func aRefusedSleepTimeFallsBackToWhatTheMicUses() {
    let model = Controller(settings: ["enabled": false])
    model.hearMicPort("ok tinktone 0.1.0 protocol=2")
    model.hearMicPort("ok sleep_after_s=300")
    model.setMicSleepAfter(600)
    model.hearMicPort("error out of range")
    #expect(model.micSleepShown == 300)
  }

  @Test func theProtocolVersionIsHeardWhenTheMicWakes() throws {
    let model = Controller(settings: ["enabled": false])
    model.hear(try #require(MicMessage([0x41, 0x01, 0x01, 0, 0, 0])))
    #expect(model.micProtocol == 1)
  }

  @Test func theRememberedValuesAreShownBeforeTheMicIsPluggedIn() {
    let model = Controller(settings: [
      "enabled": false, "mic_firmware_version": "0.1.0", "mic_sleep_after_s": 900,
      "mic_protocol_version": 2,
    ])
    #expect(model.micFirmware == "0.1.0")
    #expect(model.micSleepShown == 900)
    #expect(model.micProtocol == 2)
  }
}
