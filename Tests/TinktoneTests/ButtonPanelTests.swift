import Testing

@testable import Tinktone

@Suite @MainActor struct ButtonPanelTests {
  @Test func modeLEDsFollowTheMic() {
    #expect(MicDrawing.modeLEDs(1) == [true, false, false, false])
    #expect(MicDrawing.modeLEDs(2) == [true, true, false, false])
    #expect(MicDrawing.modeLEDs(0) == [false, false, false, false])
    #expect(MicDrawing.modeLEDs(4) == [true, true, true, true])
  }

  @Test func liveDrawingFollowsTheFirmware() throws {
    // Execute pressed in mode 3, slot 2, with the handle a fifth of the way in.
    let message = try #require(MicMessage([0x11, 0x02, 0x0B, 0x0C, 51, 0]))
    let drawing = MicDrawing(live: message, held: true, position: 51)
    #expect(drawing.mode == 3)
    #expect(drawing.slot == 1)
    #expect(drawing.lit == [.execute])
    #expect(drawing.squeeze == 0.2)
    #expect(drawing.title == "Mode 3, slot 2")
  }

  @Test func lightlyHeldHandleIsDrawnWhereItIs() throws {
    let lightly = try #require(MicMessage([0x00, 0, 0x01, 0x08, 0, 0]))
    let drawing = MicDrawing(live: lightly, held: true, position: 0)
    #expect(drawing.squeeze == 0)
    #expect(drawing.held)
    #expect(!MicDrawing(live: lightly, held: false, position: 0).held)
  }

  @Test func liveHandleFollowsThePilot() throws {
    let squeezed = try #require(MicMessage([0x00, 0, 0x00, 0x08, 255, 0]))
    #expect(MicDrawing(live: squeezed, held: true, position: 255).squeeze == 1)
    #expect(MicDrawing(live: squeezed, held: false, position: 0).squeeze == 0)
    #expect(MicDrawing(live: squeezed, held: true, position: 255).title == "Mode off, slot 1")
  }

  /// The pilot's pitch is read every 20 ms. The live drawing reaches each reading within two
  /// readings, so it keeps up with the handle instead of easing behind it.
  @Test func theLiveDrawingKeepsUpWithThePilot() throws {
    let message = try #require(MicMessage([0x00, 0, 0x01, 0x08, 0, 0]))
    let live = MicDrawing(live: message, held: true, position: 128)
    #expect(live.live)
    #expect(MicDrawing.motionSeconds(live: true, reduceMotion: false) <= 0.04)
    #expect(MicDrawing.motionSeconds(live: true, reduceMotion: true) <= 0.04)
    // The setup guide's drawing only toggles the handle, and eases it.
    #expect(!MicDrawing().live)
    #expect(MicDrawing.motionSeconds(live: false, reduceMotion: false) == 0.3)
  }

  /// The pilot says where the handle is every 20 ms; a message says where it was when sent.
  @Test func theHandleIsDrawnWhereThePilotSaysNotTheMessage() throws {
    let older = try #require(MicMessage([0x00, 0, 0x01, 0x08, 255, 0]))
    #expect(MicDrawing(live: older, held: true, position: 51).squeeze == 0.2)
  }

  @Test func slotLEDsFillUpToTheSlot() {
    #expect(MicDrawing.slotLEDs(slot: 0) == [true, false, false, false])
    #expect(MicDrawing.slotLEDs(slot: 1) == [true, true, false, false])
    #expect(MicDrawing.slotLEDs(slot: 3) == [true, true, true, true])
  }

  @Test func theMicIsAsleepFromItsSleepMessageUntilItShowsItIsAwake() {
    let model = Controller(settings: ["enabled": false])
    model.hear(micMessage(.wake))
    #expect(!model.micAsleep)
    model.hear(micMessage(.sleep, number: 1))
    #expect(model.micAsleep)
    // The mic repeats its state after the message, before it switches off.
    model.hear(micMessage(.state, number: 1))
    #expect(model.micAsleep)
    model.hearPilot(false, position: 0)
    #expect(model.micAsleep)
    model.hear(micMessage(.wake, number: 1))
    #expect(!model.micAsleep)

    model.hear(micMessage(.sleep, number: 2))
    model.hearPilot(true, position: 40)
    #expect(!model.micAsleep)
    #expect(model.handleHeld)

    model.hear(micMessage(.sleep, number: 3))
    model.hear(micMessage(.press, .mode, number: 4))
    #expect(!model.micAsleep)
  }

  @Test func anAsleepMicIsDrawnDarkAndReleased() {
    let message = micMessage(.press, .execute, mode: 2, slot: 3, held: true, position: 200)
    let drawing = MicDrawing(live: message, held: true, position: 200, asleep: true)
    #expect(drawing.asleep)
    #expect(drawing.lit.isEmpty)
    #expect(!drawing.held)
    #expect(drawing.squeeze == 0)
    #expect(!MicDrawing(live: message, held: true, position: 200).asleep)
  }

  @Test func executeSelectsTheSlotItWasPressedIn() {
    let model = Controller(settings: ["enabled": false])
    model.show(micMessage(.press, .execute, mode: 3, slot: 2))
    #expect(model.selectedSlot == 9)
    model.show(micMessage(.press, .slot, mode: 1, slot: 3))
    model.show(micMessage(.release, .execute, mode: 1, slot: 3))
    model.show(micMessage(.press, .execute, mode: 0, slot: 3))
    #expect(model.selectedSlot == 9)
  }

  @Test func messagesGoToTheListenerInsteadOfActions() {
    let model = Controller(settings: ["enabled": false])
    var heard = [MicMessage]()
    model.listen("setup guide") { heard.append($0) }
    let press = micMessage(.press, .execute, mode: 2, slot: 1)
    model.hear(press)
    #expect(heard == [press])
    #expect(model.micMessage == press)
  }

  @Test func buttonsTabListensOnlyWhileShownAndInFront() {
    let model = Controller(settings: ["enabled": false])
    model.buttonsTabShown = true
    #expect(!model.verifying)
    model.buttonsTabActive = true
    #expect(model.verifying)
    model.hear(micMessage(.press, .execute, mode: 2, slot: 3))
    #expect(model.selectedSlot == 6)
    model.buttonsTabActive = false
    #expect(!model.verifying)
    model.buttonsTabActive = true
    model.buttonsTabShown = false
    #expect(!model.verifying)
  }

  @Test func buttonsTabLeavesTheSetupGuideListening() {
    let model = Controller(settings: ["enabled": false])
    model.buttonsTabShown = true
    model.buttonsTabActive = true
    var heard = [MicMessage]()
    model.listen("setup guide") { heard.append($0) }
    model.buttonsTabActive = false
    #expect(model.verifying)
    let press = micMessage(.press, .slot)
    model.hear(press)
    #expect(heard == [press])
  }

  @Test func onlyTheListenerThatStartedStopsListening() {
    let model = Controller(settings: ["enabled": false])
    var heard = [MicMessage]()
    model.listen("Buttons tab") { heard.append($0) }
    #expect(model.verifying)
    model.stopListening("setup guide")
    #expect(model.verifying)
    let press = micMessage(.press, .mode)
    model.hear(press)
    #expect(heard == [press])
    model.stopListening("Buttons tab")
    #expect(!model.verifying)
    #expect(model.heardMessage == nil)
  }
}
