import AppKit
import SwiftUI
import Testing

@testable import Tinktone

@Suite @MainActor struct StatusMenuTests {
  @Test func theDotIsGreenOnlyWhileListening() {
    for status in ListeningState.allCases {
      let color = StatusMenuHeader.color(status)
      #expect(color == (status == .listening ? .systemGreen : .systemRed), "\(status)")
    }
  }

  @Test func theStatusSaysWhatKeepsTinktoneFromListening() {
    #expect(StatusMenuHeader.text(.listening) == "Listening")
    #expect(StatusMenuHeader.text(.paused) == "Not listening")
    #expect(StatusMenuHeader.text(.microphone) == "Microphone access required")
  }

  @Test func theLastDictationStaysUntilTheNextOneSaysSomething() {
    let model = Controller(settings: ["enabled": false])
    #expect(model.lastDictation == nil)
    model.remember("Run the tests.")
    model.remember("")
    #expect(model.lastDictation == "Run the tests.")
  }

  @Test func theHeaderGrowsWithALongDictationUpToThreeLines() {
    func height(_ text: String) -> CGFloat {
      let model = Controller(settings: ["enabled": false])
      model.remember(text)
      return NSHostingView(rootView: StatusMenuHeader(model: model)).fittingSize.height
    }
    let long = String(repeating: "Please run the tests again. ", count: 10)
    #expect(height(long) > height("Yes."))
    #expect(height(long) == height(long + long))
  }

  @Test func theWaveformLeavesClicksToTheStatusBarButton() {
    let icon = DictatingIcon(frame: NSRect(x: 0, y: 0, width: 22, height: 22))
    icon.play(StatusIcon.dictating.image(), reduceMotion: false)
    #expect(!icon.isHidden && icon.image != nil)
    #expect(icon.hitTest(NSPoint(x: 11, y: 11)) == nil)
    icon.stop()
    #expect(icon.isHidden)
  }
}
