import Foundation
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

  @Test func anAnimationIsReadFromGetAndSetReplies() {
    #expect(MicReply("ok switch_off_animation=old_tv") == .animation(.switchingOff, .oldTV))
    #expect(MicReply("ok switch_on_animation=none\r") == .animation(.switchingOn, .none))
    #expect(MicReply("ok switch_on_animation=disco") == nil)
    #expect(MicReply("ok other_animation=band") == nil)
  }

  @Test func theNoteAsksForTheFirmwareThatBroughtTheAnimations() {
    #expect(micSettingNote(connected: true, protocolVersion: 4, needs: 4) == nil)
    #expect(micSettingNote(connected: true, protocolVersion: 3, needs: 4)
      == "Update the mic’s firmware to change this.")
    #expect(micSettingNote(connected: false, protocolVersion: 4, needs: 4)
      == "Plug in the mic’s USB cable to change this.")
  }

  @Test func anAnimationIsShownAsChosenUntilTheMicConfirmsOrRefusesIt() {
    let model = Controller(settings: ["enabled": false])
    model.setMicAnimation(.comet, for: .switchingOff)
    #expect(model.micAnimationShown(.switchingOff) == nil)
    model.hearMicPort("ok tinktone 0.3.0 protocol=4")
    model.hearMicPort("ok switch_off_animation=band")
    model.hearMicPort("ok switch_on_animation=bloom")
    model.setMicAnimation(.comet, for: .switchingOff)
    #expect(model.micAnimationShown(.switchingOff) == .comet)
    #expect(model.micAnimations[.switchingOff] == .band)
    #expect(model.micAnimationShown(.switchingOn) == .bloom)
    model.hearMicPort("ok switch_off_animation=comet")
    #expect(model.micAnimations[.switchingOff] == .comet)
    model.setMicAnimation(.drops, for: .switchingOn)
    model.hearMicPort("error not an animation")
    #expect(model.micAnimationShown(.switchingOn) == .bloom)
  }

  @Test func theRememberedAnimationsAreShownBeforeTheMicIsPluggedIn() {
    let model = Controller(settings: [
      "enabled": false, "mic_switch_off_animation": "sparkle", "mic_switch_on_animation": "disco",
    ])
    #expect(model.micAnimationShown(.switchingOff) == .sparkle)
    #expect(model.micAnimationShown(.switchingOn) == nil)
  }
}

@Suite struct MicAnimationTests {
  private struct Recorded: Decodable {
    let name: String
    let length_ms: Int
    let levels: [[Double]]
  }

  @Test func thePreviewPlaysAgainAfterAShortRest() {
    #expect(MicAnimationPreview.time(0.5, length: 2) == 0.5)
    #expect(MicAnimationPreview.time(2.5, length: 2) == 2)
    #expect(abs(MicAnimationPreview.time(3.3, length: 2) - 0.5) < 0.001)
    #expect(MicAnimationPreview.time(-0.1, length: 2) == 0)
  }

  @Test func theArrowKeysStopAtTheEndsOfTheList() {
    #expect(MicAnimationChoices.moved(.band, by: 1) == .comet)
    #expect(MicAnimationChoices.moved(.none, by: -1) == .none)
    #expect(MicAnimationChoices.moved(.handover, by: 1) == .handover)
  }

  @Test func theDrawingPlaysWhatTheMicPlays() throws {
    let url = try #require(
      Bundle.module.url(
        forResource: "led-animations", withExtension: "json", subdirectory: "Fixtures"))
    let recorded = try JSONDecoder().decode([Recorded].self, from: Data(contentsOf: url))
    #expect(recorded.map(\.name) == MicAnimation.allCases.map(\.rawValue))
    for (animation, mic) in zip(MicAnimation.allCases, recorded) {
      #expect(Int((animation.length * 1000).rounded()) == mic.length_ms, "\(mic.name)")
      for (step, levels) in mic.levels.enumerated() {
        let shown = animation.levels(at: Double(step) * 0.05)
        #expect(
          zip(shown, levels).allSatisfy { abs($0 - $1) < 0.001 }, "\(mic.name) at \(step * 50) ms")
      }
    }
  }
}
