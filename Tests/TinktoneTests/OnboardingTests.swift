import AVFoundation
import Foundation
import SwiftUI
import Testing

@testable import Tinktone

@Suite @MainActor struct OnboardingTests {
  @Test func buttonTestProvesEachButtonItHearsPressed() {
    var test = ButtonTest()
    #expect(test.proved.isEmpty)
    test.hear(micMessage(.state))
    test.hear(micMessage(.release, .mode))
    #expect(test.proved.isEmpty)
    test.hear(micMessage(.press, .execute))
    test.hear(micMessage(.press, .slot))
    #expect(test.proved == [.execute, .slot])
    #expect(!test.passed)
    test.hear(micMessage(.press, .mode, mode: 0))
    #expect(test.passed)
  }

  @Test func levelCheckNeedsASecondOfHealthySpeech() {
    var check = LevelCheck()
    for _ in 0..<20 {
      check.hear(0.2)
      check.hear(1)
    }
    #expect(!check.passed)
    for _ in 0..<19 { check.hear(0.7) }
    #expect(!check.passed)
    check.hear(0.5)
    #expect(check.passed)
    check.hear(0)
    #expect(check.passed)
  }

  @Test func recordedSpeechAtTheMiddleOfTheMeterPassesTheLevelCheck() throws {
    // As recorded, the speech peaks at 0.71, about the middle of the meter, and dips below the
    // healthy level between words.
    let levels = try meterLevels("speech")
    #expect((0.65...0.75).contains(levels.max() ?? 0))
    var check = LevelCheck()
    for level in levels { check.hear(level) }
    #expect(check.passed)
  }

  @Test func aPauseLongerThanAFifthOfASecondStartsTheCountAgain() {
    var check = LevelCheck()
    for _ in 0..<15 { check.hear(0.6) }
    for _ in 0..<5 { check.hear(0.3) }
    for _ in 0..<15 { check.hear(0.6) }
    #expect(!check.passed)
    // A dip of 4 blocks, 0.2 s, between words keeps the count.
    for _ in 0..<4 { check.hear(0.3) }
    for _ in 0..<5 { check.hear(0.6) }
    #expect(check.passed)
  }

  @Test func levelIsHeardOnlyOnTheLevelStep() {
    let model = Controller(settings: [:])
    let setup = Setup(model: model)
    for _ in 0..<30 { model.level = 0.7 }
    #expect(setup.level.run == 0)
    while setup.step != .level { setup.forward() }
    for _ in 0..<30 { model.level = 0.7 }
    #expect(setup.isComplete(.level))
  }

  @Test func picksOnlyAnInputThatAppearedLater() {
    let baseline: Set = ["MacBook Pro Microphone", "USB Audio Device"]
    #expect(Setup.newInput(["MacBook Pro Microphone", "USB Audio Device"], since: baseline) == nil)
    #expect(
      Setup.newInput(["USB Audio Device", "USB PnP Sound Device"], since: baseline)
        == "USB PnP Sound Device")
    #expect(Setup.newInput([], since: baseline) == nil)
  }

  @Test func permissionAndHardwareStepsFollowTheController() {
    let model = Controller(settings: [
      "device_name": "USB Audio Device", "mic_firmware_version": "0.2.1", "mic_protocol_version": 3,
    ])
    let setup = Setup(model: model)
    #expect(setup.isComplete(.welcome) && setup.isComplete(.done))
    #expect(!setup.isComplete(.connect))
    model.devices = ["USB Audio Device"]
    // The adapter alone isn't enough: the mic answers over its USB-C cable too.
    #expect(!setup.isComplete(.connect))
    model.hearMicPort("ok tinktone 0.2.1 protocol=3")
    #expect(setup.isComplete(.connect))
    #expect(!setup.isComplete(.microphone))
    model.mic = true
    #expect(setup.isComplete(.microphone))
    #expect(!setup.isComplete(.accessibility))
    model.access = true
    #expect(setup.isComplete(.accessibility))
    for step in [SetupStep.level, .buttons, .trial] {
      #expect(!setup.isComplete(step))
      #expect(step.skippable)
    }
    for step in [
      SetupStep.welcome, .connect, .microphone, .language, .accessibility, .notifications, .done,
    ] {
      #expect(!step.skippable)
    }
  }

  @Test func notificationStepAsksOnceThenGoesOn() {
    let model = Controller(settings: [:])
    let notifier = FakeNotifier()
    model.notifier = notifier
    let setup = Setup(model: model)
    while setup.step != .notifications { setup.forward() }
    #expect(setup.isComplete(.notifications))
    setup.forward()
    #expect(notifier.asked == 1)
    #expect(setup.step == .notifications)
    notifier.answer(.denied)
    #expect(model.notifications == .denied)
    #expect(setup.step == .trial)
    setup.backward()
    setup.forward()
    #expect(notifier.asked == 1)
    #expect(setup.step == .trial)
  }

  @Test func languageStepFollowsSpeechReadiness() {
    let model = Controller(settings: [:])
    let setup = Setup(model: model)
    #expect(!setup.isComplete(.language))
    model.speechLanguages = [model.speechLocale]
    #expect(setup.isComplete(.language))
  }

  @Test func buttonStepHearsTheMicOnlyWhileOpen() {
    let model = Controller(settings: [:])
    let setup = Setup(model: model)
    model.hear(micMessage(.press, .mode))
    while setup.step != .buttons { setup.forward() }
    #expect(setup.buttons.proved.isEmpty)
    #expect(model.verifying)
    for control in [MicMessage.Control.mode, .slot, .execute] { model.hear(micMessage(.press, control)) }
    #expect(setup.isComplete(.buttons))
    setup.forward()
    #expect(!model.verifying)
    #expect(model.heardMessage == nil)
  }

  @Test func connectStepAsksForTheMicsUSBCable() {
    #expect(
      Setup.connectSteps.last
        == "Plug the mic’s USB-C cable into your Mac too, so Tinktone can check its firmware.")
  }

  @Test func connectStepWaitsForTheAdapterAndTheMicsUSBCable() {
    let adapter = "Waiting for the adapter…"
    let cable = "Waiting for the mic’s USB-C cable…"
    #expect(Setup.connectWaitsFor(adapter: false, connected: false, other: nil) == adapter)
    #expect(Setup.connectWaitsFor(adapter: false, connected: true, other: nil) == adapter)
    #expect(Setup.connectWaitsFor(adapter: true, connected: false, other: nil) == cable)
    // The Tinktone firmware answers on its settings port; a mic from the box shows its mic disk.
    #expect(Setup.connectWaitsFor(adapter: true, connected: true, other: nil) == nil)
    #expect(Setup.connectWaitsFor(adapter: true, connected: false, other: .stock(.ting)) == nil)
  }

  @Test func buttonStepTellsTheFirmwareOnlyBySureSigns() {
    let all = ["Mode", "Slot", "Execute"]
    let press = "Now press " + ListFormatter.localizedString(byJoining: all) + "."
    let cable = "Plug the mic’s USB-C cable into your Mac so Tinktone can check its firmware."
    // The Tinktone firmware: data on the line-out, or an answer on the settings port.
    #expect(buttonStepLine(left: all, heard: true, connected: false, other: nil, flash: .idle) == press)
    #expect(buttonStepLine(left: all, heard: false, connected: true, other: nil, flash: .idle) == press)
    // Teenage Engineering's mic disk: the offer to install speaks instead.
    for mic: BootDrive.Mic in [.fxMic, .ting] {
      #expect(
        buttonStepLine(left: all, heard: false, connected: false, other: .stock(mic), flash: .idle)
          == nil)
    }
    // Silence is no sign of either firmware.
    #expect(buttonStepLine(left: all, heard: false, connected: false, other: nil, flash: .idle) == cable)
  }

  @Test func buttonStepLeavesTheLineToARunningFlash() {
    let all = ["Mode", "Slot", "Execute"]
    let drive = BootDrive(root: URL(fileURLWithPath: "/Volumes/FX MIC BOOT"), mic: .fxMic)
    // The mic disk is gone while the mic is on its boot drive.
    for state: MicFlash.State in [
      .waiting(.tinktone), .copying(.tinktone), .restarting(.tinktone), .notBack(.tinktone),
      .mismatch(.tinktone, drive),
    ] {
      #expect(buttonStepLine(left: all, heard: false, connected: false, other: nil, flash: state) == nil)
    }
    // Once the Tinktone firmware answers, the button test goes on.
    #expect(
      buttonStepLine(left: all, heard: false, connected: true, other: nil, flash: .idle)?
        .hasPrefix("Now press ") == true)
    #expect(
      buttonStepLine(left: all, heard: false, connected: false, other: nil, flash: .failed("x"))
        == "Plug the mic’s USB-C cable into your Mac so Tinktone can check its firmware.")
  }

  @Test func guideRedrawsWhenTheMicsFirmwareShowsOrAnswers() {
    // The mic said this version before, so the answer changes no setting.
    let model = Controller(settings: ["mic_firmware_version": "0.2.1", "mic_protocol_version": 3])
    let setup = Setup(model: model)
    var changes = 0
    let watch = setup.objectWillChange.sink { changes += 1 }
    model.hearMicPort("ok tinktone 0.2.1 protocol=3")
    #expect(model.micConnected)
    #expect(changes > 0)
    watch.cancel()
  }

  @Test func trialShowsTheDictationAndLetsGoWhenClosed() {
    let model = Controller(settings: [:])
    let setup = Setup(model: model)
    while setup.step != .trial { setup.forward() }
    model.previewDictation?(.success(""))
    #expect(!setup.isComplete(.trial))
    #expect(!setup.problem.isEmpty)
    model.previewDictation?(.success("hello"))
    #expect(setup.transcript == "hello")
    #expect(setup.problem.isEmpty)
    #expect(setup.isComplete(.trial))
    setup.close()
    #expect(model.previewDictation == nil)
  }

  @Test func closedGuideStopsWatchingTheController() {
    let model = Controller(settings: [:])
    let setup = Setup(model: model)
    var changes = 0
    let watch = setup.objectWillChange.sink { changes += 1 }
    model.level = 0.5
    #expect(changes == 0)
    model.mic = true
    #expect(changes == 1)
    setup.close()
    changes = 0
    model.mic = false
    #expect(changes == 0)
    watch.cancel()
  }

  @Test func finishingAfterTheLastStepClosesTheGuide() {
    let setup = Setup(model: Controller(settings: [:]))
    var finished = false
    setup.finished = { finished = true }
    setup.backward()
    #expect(setup.step == .welcome)
    for _ in SetupStep.allCases.dropLast() { setup.forward() }
    #expect(setup.step == .done && !finished)
    setup.forward()
    #expect(finished)
  }

  @Test func finishIsAsWideAsContinueSoItsFocusRingFits() {
    let sizes = [false, true].map { NSHostingView(rootView: ForwardLabel(done: $0)).fittingSize }
    #expect(sizes[0].width > 0)
    #expect(sizes[0] == sizes[1])
  }
}

/// What the level meter shows for a recorded fixture, one level for each 50 ms block, as the
/// controller works it out from the block's RMS.
func meterLevels(_ name: String) throws -> [Double] {
  let url = try #require(
    Bundle.module.url(forResource: name, withExtension: "wav", subdirectory: "Fixtures"))
  let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatInt16, interleaved: false)
  let block = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 800))
  var detector = Detector([:])
  var levels = [Double]()
  while file.framePosition + 800 <= file.length {
    try file.read(into: block, frameCount: 800)
    let channel = try #require(block.int16ChannelData)
    let (_, rms) = detector.process(Array(UnsafeBufferPointer(start: channel[0], count: 800)), held: true)
    levels.append(InputMeter.level(rms: rms, previous: levels.last ?? 0))
  }
  return levels
}
