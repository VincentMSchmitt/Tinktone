import Testing

@testable import Tinktone

@Suite @MainActor struct ButtonPanelTests {
  @Test func modeLEDsFollowTheMic() {
    #expect(MicDrawing.modeLEDs(MicDrawing.mode(bank: 0)) == [true, false, false, false])
    #expect(MicDrawing.modeLEDs(MicDrawing.mode(bank: 1)) == [true, true, false, false])
    #expect(MicDrawing.modeLEDs(MicDrawing.mode(bank: nil)) == [false, false, false, false])
    #expect(MicDrawing.modeLEDs(4) == [true, true, true, true])
  }

  @Test func liveDrawingFollowsTheFirmware() throws {
    // Execute pressed in mode 3, slot 2, with the handle a fifth of the way in.
    let message = try #require(MicMessage([0x11, 0x02, 0x0B, 0x0C, 51, 0]))
    let drawing = MicDrawing(live: message, pilot: true)
    #expect(drawing.mode == 3)
    #expect(drawing.slot == 1)
    #expect(drawing.lit == [.execute])
    #expect(drawing.squeeze == MicDrawing.heldSqueeze)
    #expect(drawing.title == "Mode 3, slot 2")
  }

  @Test func liveHandleFollowsThePilotAndPosition() throws {
    let squeezed = try #require(MicMessage([0x00, 0, 0x00, 0x08, 255, 0]))
    #expect(MicDrawing(live: squeezed, pilot: true).squeeze == 1)
    #expect(MicDrawing(live: squeezed, pilot: false).squeeze == 0)
    #expect(MicDrawing(live: squeezed, pilot: true).title == "Mode off, slot 1")
  }

  @Test func slotLEDsFillUpToTheSlot() {
    #expect(MicDrawing.slotLEDs(slot: 0) == [true, false, false, false])
    #expect(MicDrawing.slotLEDs(slot: 1) == [true, true, false, false])
    #expect(MicDrawing.slotLEDs(slot: 3) == [true, true, true, true])
  }

  @Test func aToneSelectsItsSlotAndLightsWhatChanged() {
    let model = Controller(settings: ["enabled": false])
    #expect(model.show(0) == [.execute])
    #expect(model.show(2) == [.execute, .slot])
    #expect(model.selectedSlot == 2)
    #expect(model.show(6) == [.execute, .mode])
    #expect(model.selectedSlot == 6)
    #expect(model.show(1) == [.execute, .mode, .slot])
    #expect(model.selectedSlot == 1)
  }

  @Test func modeOffChangesOnlyTheMode() {
    let model = Controller(settings: ["enabled": false])
    model.selectedSlot = 5
    #expect(model.show(modeOff) == [.execute, .mode])
    #expect(model.modeOffShown)
    #expect(model.selectedSlot == 5)
    #expect(model.show(modeOff) == [.execute])
    #expect(model.show(5) == [.execute, .mode])
    #expect(!model.modeOffShown)
  }

  @Test func choosingASlotEndsModeOff() {
    let model = Controller(settings: ["enabled": false])
    model.show(modeOff)
    model.selectedSlot = 4
    #expect(!model.modeOffShown)
  }

  @Test func buttonsTabListensOnlyWhileShownAndInFront() {
    let model = Controller(settings: ["enabled": false])
    model.buttonsTabShown = true
    #expect(!model.verifying)
    model.buttonsTabActive = true
    #expect(model.verifying)
    model.heardTone?(6)
    #expect(model.selectedSlot == 6)
    #expect(model.pressed == [.execute, .mode, .slot])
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
    var heard = [Int]()
    model.listen("setup guide") { heard.append($0) }
    model.buttonsTabActive = false
    #expect(model.verifying)
    model.heardTone?(1)
    #expect(heard == [1])
  }

  @Test func onlyTheListenerThatStartedStopsListening() {
    let model = Controller(settings: ["enabled": false])
    var heard = [Int]()
    model.listen("Buttons tab") { heard.append($0) }
    #expect(model.verifying)
    model.stopListening("setup guide")
    #expect(model.verifying)
    model.heardTone?(3)
    #expect(heard == [3])
    model.stopListening("Buttons tab")
    #expect(!model.verifying)
    #expect(model.heardTone == nil)
  }
}
