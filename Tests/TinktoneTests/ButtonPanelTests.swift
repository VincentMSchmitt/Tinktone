import Testing

@testable import Tinktone

@Suite @MainActor struct ButtonPanelTests {
  @Test func modeLEDsFollowTheMic() {
    #expect(MicDrawing.modeLEDs(bank: 0) == [true, false, false, false])
    #expect(MicDrawing.modeLEDs(bank: 1) == [false, true, false, false])
    #expect(MicDrawing.modeLEDs(bank: nil) == [false, false, false, false])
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

  @Test func buttonsOffChangesOnlyTheMode() {
    let model = Controller(settings: ["enabled": false])
    model.selectedSlot = 5
    #expect(model.show(buttonsOff) == [.execute, .mode])
    #expect(model.buttonsOffShown)
    #expect(model.selectedSlot == 5)
    #expect(model.show(buttonsOff) == [.execute])
    #expect(model.show(5) == [.execute, .mode])
    #expect(!model.buttonsOffShown)
  }

  @Test func choosingASlotEndsButtonsOff() {
    let model = Controller(settings: ["enabled": false])
    model.show(buttonsOff)
    model.selectedSlot = 4
    #expect(!model.buttonsOffShown)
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
