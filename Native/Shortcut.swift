import AppKit

struct Shortcut {
  static let allowed: NSEvent.ModifierFlags = [.control, .option, .shift, .command]
  let code: UInt16
  let modifiers: NSEvent.ModifierFlags
  let key: String
  var flags: CGEventFlags { CGEventFlags(rawValue: UInt64(modifiers.rawValue)) }
  var id: String { "shortcut:\(code):\(modifiers.rawValue):\(key)" }
  var label: String {
    var result = ""
    if modifiers.contains(.control) { result += "⌃" }
    if modifiers.contains(.option) { result += "⌥" }
    if modifiers.contains(.shift) { result += "⇧" }
    if modifiers.contains(.command) { result += "⌘" }
    return result + key
  }
  init?(_ id: String) {
    let parts = id.split(separator: ":", maxSplits: 3)
    guard parts.count == 4, parts[0] == "shortcut", let code = UInt16(parts[1]), code < 128,
      let bits = UInt(parts[2])
    else { return nil }
    self.code = code
    modifiers = NSEvent.ModifierFlags(rawValue: bits).intersection(Self.allowed)
    key = String(parts[3])
  }
  init(event: NSEvent) {
    code = event.keyCode
    modifiers = event.modifierFlags.intersection(Self.allowed)
    let names: [UInt16: String] = [
      36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 53: "⎋", 76: "Enter", 115: "Home", 116: "Page Up",
      117: "⌦", 119: "End", 121: "Page Down", 123: "←", 124: "→", 125: "↓", 126: "↑",
    ]
    let text = event.characters(byApplyingModifiers: []) ?? event.charactersIgnoringModifiers ?? ""
    if let name = names[event.keyCode] {
      key = name
    } else if let value = text.unicodeScalars.first?.value, (0xF704...0xF726).contains(value) {
      key = "F" + String(value - 0xF703)
    } else {
      key = text.isEmpty ? "Key \(event.keyCode)" : text.uppercased()
    }
  }
}

func actionTitle(_ id: String) -> String {
  if let shortcut = Shortcut(id) { return shortcut.label }
  if id.hasPrefix("type:") { return String(id.dropFirst(5)) + " ↩" }
  return [
    "enter": "↩ Return", "escape": "⎋ Escape", "esc_esc": "⎋ ⎋", "ctrl_c": "⌃C", "ctrl_d": "⌃D",
    "tab": "⇥ Tab", "shift_tab": "⇧⇥", "shift_enter": "⇧↩", "up": "↑", "down": "↓", "left": "←",
    "right": "→", "space": "Space", "backspace": "⌫", "cmd_v": "⌘V", "key_1": "1", "key_2": "2",
    "key_3": "3", "noop": "Unassigned",
  ][id] ?? id
}
