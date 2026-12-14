import Foundation
import Testing

@testable import Tinktone

@Suite @MainActor struct OnboardingTests {
  @Test func buttonTestProvesEachButtonFromTheTones() {
    var test = ButtonTest()
    #expect(test.proved.isEmpty)
    #expect(test.hear(0) == [.execute])
    #expect(test.hear(0) == [.execute])
    #expect(test.proved == [.execute])
    #expect(test.hear(1) == [.execute, .slot])
    #expect(test.proved == [.execute, .slot])
    #expect(!test.passed)
    #expect(test.hear(5) == [.execute, .mode])
    #expect(test.passed)
  }

  @Test func modeIsProvedByAToneOfTheOtherMode() {
    var test = ButtonTest()
    test.hear(2)
    #expect(test.hear(6) == [.execute, .mode])
    #expect(test.proved == [.execute, .mode])
  }

  @Test func levelCheckNeedsASecondOfHealthySpeechInARow() {
    var check = LevelCheck()
    for _ in 0..<20 {
      check.hear(0.2)
      check.hear(1)
    }
    #expect(!check.passed)
    // A tone: 10 blocks held, then the meter decays by 0.1 a block. Repeated, it never passes.
    for _ in 0..<5 {
      for _ in 0..<10 { check.hear(0.9) }
      for step in 1...6 { check.hear(0.9 - 0.1 * Double(step)) }
    }
    #expect(!check.passed)
    for _ in 0..<19 { check.hear(0.7) }
    #expect(!check.passed)
    check.hear(0.5)
    #expect(check.passed)
    check.hear(0)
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
    let model = Controller(settings: ["device_name": "USB Audio Device"])
    let setup = Setup(model: model)
    #expect(setup.isComplete(.welcome) && setup.isComplete(.done))
    #expect(!setup.isComplete(.connect))
    model.devices = ["USB Audio Device"]
    #expect(setup.isComplete(.connect))
    #expect(!setup.isComplete(.microphone))
    model.mic = true
    #expect(setup.isComplete(.microphone))
    #expect(!setup.isComplete(.accessibility))
    model.access = true
    #expect(setup.isComplete(.accessibility))
    for step in [SetupStep.level, .tones, .buttons, .trial] {
      #expect(!setup.isComplete(step))
      #expect(step.skippable)
    }
    for step in [SetupStep.welcome, .microphone, .engine, .accessibility, .done] {
      #expect(!step.skippable)
    }
  }

  @Test func engineStepChecksWhatTheEngineNeeds() {
    let model = Controller(settings: ["stt_backend": "apple"])
    let setup = Setup(model: model)
    #expect(!setup.isComplete(.engine))
    model.speech = true
    #expect(setup.isComplete(.engine))
    model.config = ["stt_backend": "whisper-cpp", "stt_model": "/missing/ggml-base.bin"]
    #expect(!setup.isComplete(.engine))
    model.config["stt_model"] = "/bin/sh"
    #expect(setup.isComplete(.engine))
    model.config = ["stt_backend": "macwhisper", "mw_binary": "/missing/mw"]
    #expect(!setup.isComplete(.engine))
    model.config["mw_binary"] = "/bin/sh"
    #expect(setup.isComplete(.engine))
    model.config = ["stt_backend": "openai-whisper"]
    #expect(setup.isComplete(.engine) == (findTool("whisper") != nil))
  }

  @Test func buttonStepHearsTonesOnlyWhileOpen() {
    let model = Controller(settings: [:])
    let setup = Setup(model: model)
    while setup.step != .buttons { setup.forward() }
    #expect(model.verifying)
    model.heardTone?(0)
    model.heardTone?(1)
    model.heardTone?(4)
    #expect(setup.isComplete(.buttons))
    setup.forward()
    #expect(!model.verifying)
    #expect(model.heardTone == nil)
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
}
