import AppKit
import Testing

@testable import Tinktone

@Suite @MainActor struct FeedbackTests {
  @Test func everySystemSoundLoads() {
    #expect(DictationAlert.sound("") == nil)
    for name in DictationAlert.names { #expect(DictationAlert.sound(name) != nil, "\(name)") }
    print("Verified", DictationAlert.names.count, "sound files")
  }

  @Test func onlyPostedDictationIsConfirmed() {
    #expect(DictationAlert.shouldConfirm(action: "transcript", text: "hello", posted: true))
    #expect(!DictationAlert.shouldConfirm(action: "transcript", text: "hello", posted: false))
    #expect(!DictationAlert.shouldConfirm(action: "transcript", text: " ", posted: true))
    #expect(!DictationAlert.shouldConfirm(action: "type:yes", text: nil, posted: true))
    #expect(!DictationAlert.shouldConfirm(action: "enter", text: nil, posted: true))
  }

  @Test(arguments: ListeningState.allCases)
  func statusColorAndPermission(state: ListeningState) {
    if state == .paused { #expect(state.color == .systemRed) }
    #expect(
      (state.permission != nil) == [.microphone, .accessibility, .recognition].contains(state))
  }
}
