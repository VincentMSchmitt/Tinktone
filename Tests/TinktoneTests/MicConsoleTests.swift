import Foundation
import Testing

@testable import Tinktone

/// Plays CircuitPython's serial console around a restart: what Tinktone types is a list, and time
/// moves only when a test says so.
final class ConsoleBench {
  var typed = [String]()
  var timers = [() -> Void]()
  var results = [Bool]()
  var restart: ConsoleRestart!

  init() {
    restart = ConsoleRestart(
      write: { [unowned self] in typed.append($0) },
      after: { [unowned self] _, action in timers.append(action) },
      done: { [unowned self] in results.append($0) })
  }
  /// Fires the timers that are due, as if time had passed.
  func wait() {
    let due = timers
    timers = []
    for action in due { action() }
  }
}

@Suite struct ConsoleRestartTests {
  @Test func ctrlCAndAKeyReachThePromptAndTheResetClosesTheConsole() {
    let bench = ConsoleBench()
    bench.restart.start()
    #expect(bench.typed == ["\u{3}"])
    bench.restart.heard("Traceback ...\r\nKeyboardInterrupt: \r\nCode done running.\r\n")
    bench.wait()
    #expect(bench.typed == ["\u{3}", "\r"])
    bench.restart.heard("Adafruit CircuitPython 11.0.0 on 2026-12-08\r\n>")
    bench.restart.heard(">> ")
    #expect(bench.typed == ["\u{3}", "\r", ConsoleRestart.resetLine])
    bench.restart.closed()
    #expect(bench.results == [true])
  }

  @Test func aPromptFromBeforeTheKeyDoesNotCount() {
    let bench = ConsoleBench()
    bench.restart.start()
    bench.restart.heard(">>> ")
    bench.wait()
    #expect(bench.typed == ["\u{3}", "\r"])
  }

  @Test func withoutAPromptItTriesAgainThenGivesUp() {
    let bench = ConsoleBench()
    bench.restart.start()
    bench.wait()
    bench.wait()
    #expect(bench.typed == ["\u{3}", "\r", "\u{3}"])
    bench.wait()
    bench.wait()
    #expect(bench.typed == ["\u{3}", "\r", "\u{3}", "\r"])
    #expect(bench.results == [false])
    bench.restart.closed()
    #expect(bench.results == [false])
  }

  @Test func aConsoleThatStaysOpenAfterTheResetDidNotRestartTheMic() {
    let bench = ConsoleBench()
    bench.restart.start()
    bench.wait()
    bench.restart.heard(">>> ")
    bench.wait()
    #expect(bench.results == [false])
  }

  @Test func aConsoleThatClosesBeforeTheResetDidNotRestartTheMic() {
    let bench = ConsoleBench()
    bench.restart.start()
    bench.restart.closed()
    #expect(bench.results == [false])
  }
}

@Suite struct MicConsoleTests {
  @Test func theConsoleIsTheMicsCdcDataInterface() {
    let vendor = MicConsole.vendor
    let product = MicConsole.product
    #expect(
      MicConsole.isConsole(interface: "CircuitPython CDC data", vendor: vendor, product: product))
    #expect(
      !MicConsole.isConsole(interface: "CircuitPython CDC2 data", vendor: vendor, product: product))
    #expect(
      !MicConsole.isConsole(
        interface: "CircuitPython CDC control", vendor: vendor, product: product))
    #expect(!MicConsole.isConsole(interface: "CircuitPython CDC data", vendor: vendor, product: 1))
    #expect(!MicConsole.isConsole(interface: "CircuitPython CDC data", vendor: nil, product: nil))
    #expect(!MicConsole.isConsole(interface: nil, vendor: vendor, product: product))
  }
}
