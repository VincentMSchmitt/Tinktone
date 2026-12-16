import AppKit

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
