import AppKit
import Speech

let keys: [String: (CGKeyCode, CGEventFlags)] = [
  "enter": (36, []), "escape": (53, []), "ctrl_c": (8, .maskControl), "ctrl_d": (2, .maskControl),
  "tab": (48, []), "shift_tab": (48, .maskShift), "shift_enter": (36, .maskShift), "up": (126, []),
  "down": (125, []), "left": (123, []), "right": (124, []), "backspace": (51, []),
  "space": (49, []), "cmd_v": (9, .maskCommand),
]
let actions =
  keys.keys.sorted() + [
    "esc_esc", "key_1", "key_2", "key_3", "type:yes", "type:continue", "type:/clear",
    "type:/compact", "noop",
  ]

func emit(_ id: String, text: String? = nil) -> Bool {
  var success = true
  func press(_ code: CGKeyCode, _ flags: CGEventFlags = [], _ chars: [UInt16] = []) {
    for down in [true, false] {
      guard let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down) else {
        success = false
        return
      }
      event.flags = flags
      if !chars.isEmpty {
        event.keyboardSetUnicodeString(stringLength: chars.count, unicodeString: chars)
      }
      event.post(tap: .cghidEventTap)
    }
  }
  func type(_ message: String) {
    var chunk = [UInt16]()
    for scalar in message.unicodeScalars {
      let units = String(scalar).utf16
      if chunk.count + units.count > 20 {
        press(0, [], chunk)
        chunk = []
      }
      chunk += units
    }
    if !chunk.isEmpty { press(0, [], chunk) }
  }
  if let text {
    type(text)
  } else if let shortcut = Shortcut(id) {
    press(shortcut.code, shortcut.flags)
  } else if let (code, flags) = keys[id] {
    press(code, flags)
  } else if id == "esc_esc" {
    press(53)
    press(53)
  } else if id.hasPrefix("type:"), id.count > 5 {
    type(String(id.dropFirst(5)))
    press(36)
  } else if ["key_1", "key_2", "key_3"].contains(id) {
    type(String(id.suffix(1)))
  } else {
    return false
  }
  return success
}

func appleSpeech(_ url: URL, _ locale: String) throws -> String {
  guard SFSpeechRecognizer.authorizationStatus() == .authorized else {
    throw Failure("Allow Speech Recognition in General")
  }
  guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: locale)),
    recognizer.supportsOnDeviceRecognition
  else { throw Failure("On-device speech unavailable for this language") }
  let request = SFSpeechURLRecognitionRequest(url: url)
  request.requiresOnDeviceRecognition = true
  request.shouldReportPartialResults = false
  let done = DispatchSemaphore(value: 0)
  var result: Result<String, Error> = .failure(Failure("Recognition timed out"))
  let task = recognizer.recognitionTask(with: request) { response, error in
    if let response, response.isFinal {
      result = .success(response.bestTranscription.formattedString)
      done.signal()
    } else if let error {
      result = .failure(error)
      done.signal()
    }
  }
  if done.wait(timeout: .now() + 60) == .timedOut {
    task.cancel()
    throw Failure("Speech timed out")
  }
  return try result.get()
}

/// Where engine programs are looked for.
let toolPaths = [
  "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", home.path + "/.local/bin",
]

/// The path of an engine program, given by name or by absolute path, if it is installed.
func findTool(_ name: String) -> String? {
  (name.hasPrefix("/") ? [name] : toolPaths.map { $0 + "/" + name }).first(
    where: fm.isExecutableFile)
}

func transcribe(_ clip: [Int16], _ c: Config) throws -> String {
  let directory = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try fm.createDirectory(
    at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
  defer { try? fm.removeItem(at: directory) }
  let input = directory.appendingPathComponent("utt.wav")
  let output = directory.appendingPathComponent("out.txt")
  try wav(clip).write(to: input)
  let model = c["stt_model"] as? String ?? ""
  var args = [String]()
  var mode = "all"
  switch c["stt_backend"] as? String {
  case "apple":
    return try appleSpeech(input, c["speech_locale"] as? String ?? Locale.current.identifier)
  case "whisper-cpp":
    guard !model.isEmpty else { throw Failure("Choose a whisper.cpp model file in Settings") }
    args = [
      "whisper-cli", "-f", "{file}", "-nt", "-l", "auto", "-m",
      (model as NSString).expandingTildeInPath,
    ]
  case "openai-whisper":
    args = [
      "whisper", "{file}", "--model", model.isEmpty ? "base" : model, "--output_format", "txt",
      "--output_dir", "{output_dir}",
    ]
    mode = "dir"
  case "custom":
    args = c["stt_command"] as? [String] ?? []
    mode = c["stt_output"] as? String ?? "last_line"
  default:
    args = [
      c["mw_binary"] as? String ?? "/Applications/MacWhisper.app/Contents/MacOS/mw", "transcribe",
      "{file}",
    ]
    if !model.isEmpty { args += ["--model", model] }
    mode = "last_line"
  }
  guard !args.isEmpty else { throw Failure("Missing stt_command in config.json") }
  let task = Process()
  let name = args.removeFirst()
  guard let binary = findTool(name) else { throw Failure("Cannot find " + name) }
  task.executableURL = URL(fileURLWithPath: binary)
  task.environment = ProcessInfo.processInfo.environment.merging([
    "PATH": toolPaths.joined(separator: ":")
  ]) { _, new in new }
  task.arguments = args.map {
    $0.replacingOccurrences(of: "{file}", with: input.path).replacingOccurrences(
      of: "{output}", with: output.path
    ).replacingOccurrences(of: "{output_dir}", with: directory.path)
  }
  let stdout = directory.appendingPathComponent("stdout")
  try Data().write(to: stdout)
  let file = try FileHandle(forWritingTo: stdout)
  task.standardOutput = file
  task.standardError = FileHandle.nullDevice
  let done = DispatchSemaphore(value: 0)
  task.terminationHandler = { _ in done.signal() }
  try task.run()
  if done.wait(timeout: .now() + 120) == .timedOut {
    task.terminate()
    throw Failure("Transcription timed out")
  }
  try file.close()
  guard task.terminationStatus == 0 else {
    throw Failure("Transcription failed. Check the engine settings.")
  }
  if mode == "dir" {
    guard
      let txt = try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil).filter({
        $0.pathExtension == "txt" && $0 != output
      }).sorted(by: { $0.path < $1.path }).last
    else { throw Failure("No text output") }
    return try String(contentsOf: txt, encoding: .utf8)
  }
  if mode == "file" { return try String(contentsOf: output, encoding: .utf8) }
  let lines = try String(contentsOf: stdout, encoding: .utf8).split(separator: "\n").map {
    $0.trimmingCharacters(in: .whitespaces)
  }.filter { !$0.isEmpty && !$0.lowercased().hasPrefix("transcribing") }
  return mode == "all" ? lines.joined(separator: " ") : lines.last ?? ""
}
