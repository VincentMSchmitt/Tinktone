import Foundation

/// The model can approve a proposed edit but never supplies text for the keyboard.
protocol CorrectionModel {
  func accepts(original: String, edit: String, locale: String) async throws -> Bool
}

struct IntelligentCleanup {
  let model: any CorrectionModel

  func process(_ text: String, locale: String) async throws -> String {
    let natural = DictationCleanup.natural.process(text, locale: locale)
    try Task.checkCancellation()
    guard let edit = Self.proposal(for: natural, locale: locale) else { return natural }
    do {
      let accepted = try await model.accepts(original: natural, edit: edit, locale: locale)
      try Task.checkCancellation()
      return accepted ? edit : natural
    } catch {
      try Task.checkCancellation()
      return natural
    }
  }

  /// Keep literal examples and complex, multi-correction passages intact.
  static func proposal(for text: String, locale: String) -> String? {
    guard !text.isEmpty, text.count <= 1200,
      DictationCleanup.quoted.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) == nil
    else { return nil }
    let marker: NSRegularExpression
    switch Locale(identifier: locale).language.languageCode?.identifier {
    case "en": marker = english
    case "de": marker = german
    default: return nil
    }
    let matches = marker.matches(in: text, range: NSRange(text.startIndex..., in: text))
    guard let match = matches.first else { return repetition(in: text) }
    guard matches.count == 1, let span = Range(match.range, in: text) else { return nil }

    let before = String(text[..<span.lowerBound]).trimmingCharacters(in: separators)
    let after = String(text[span.upperBound...]).trimmingCharacters(in: .whitespaces)
    guard !before.isEmpty else { return nil }
    // Preserve all completed sentences preceding the one being corrected.
    let boundary = before.range(of: #"[.!?]\s+"#, options: [.regularExpression, .backwards])
    let start = boundary?.upperBound ?? before.startIndex
    let prefix = String(before[..<start])
    let clause = String(before[start...])
    let explicit = match.range(at: 1).location != NSNotFound
    guard !after.isEmpty else {
      return explicit ? prefix.trimmingCharacters(in: .whitespaces) : nil
    }

    // A weak cue like “actually” in ordinary prose is not enough on its own.
    guard explicit || text[span].contains(where: { $0.isPunctuation }) else { return nil }
    let replacement = after.replacingOccurrences(
      of: #"(?i)^(?:call it|name it|nenn es|nenne es)\s+"#, with: "", options: .regularExpression)
    let words = replacement.split(separator: " ").count
    if !explicit, words <= 3, let anchor = clause.range(
      of: #"(?i)\b(?:called|named|to|auf|um|namens|heißt)\s+"#,
      options: [.regularExpression, .backwards]),
      clause[anchor.upperBound...].split(separator: " ").count <= 3,
      !hasNegation(String(clause[anchor.upperBound...]))
    {
      return prefix + clause[..<anchor.upperBound] + replacement
    }
    // Preserve the subject of “make the button blue … make it green”.
    if let space = clause.lastIndex(of: " "), !hasNegation(String(clause[space...])) {
      let value = replacement.replacingOccurrences(
        of: #"(?i)^(?:make it|mach (?:es|ihn|sie))\s+"#, with: "", options: .regularExpression)
      if value.split(separator: " ").count == 1, words == 1 ||
        clause.range(of: #"(?i)^(?:make |mach )"#, options: .regularExpression) != nil
      {
        return prefix + clause[...space] + value
      }
    }
    guard explicit || (!hasNegation(clause) && words >= 2) else { return nil }
    // Capitalize ordinary sentence starts without changing mixed-case identifiers.
    let first = after.prefix { !$0.isWhitespace }
    if first.contains(where: { $0.isUppercase || $0 == "_" }) { return prefix + after }
    return prefix + after.prefix(1).uppercased() + after.dropFirst()
  }

  private static func hasNegation(_ text: String) -> Bool {
    text.range(of: #"(?i)\b(?:no|not|never|nicht|nie|kein\w*)\b|n['’]t\b"#,
      options: .regularExpression) != nil
  }

  static func repetition(in text: String) -> String? {
    guard let match = repeated.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
      let duplicate = Range(match.range(at: 2), in: text)
    else { return nil }
    return text.replacingCharacters(in: duplicate, with: "")
  }

  private static let separators = CharacterSet(charactersIn: " ,.!?—–")
  private static let english = try! NSRegularExpression(
    pattern: #"(?i)(?:^|[\s,.!?—–]+)(?:((?:no[, ]+)?scratch that|no[, ]+don['’]t do that)|actually|i mean|sorry)(?=$|[\s,.!?—–])[\s,.!?—–]*"#)
  private static let german = try! NSRegularExpression(
    pattern: #"(?i)(?:^|[\s,.!?—–]+)(?:((?:nein[, ]+)?(?:streich das|vergiss das|doch nicht))|ich meine|besser gesagt|nein[, ]+lieber)(?=$|[\s,.!?—–])[\s,.!?—–]*"#)
  private static let repeated = try! NSRegularExpression(
    pattern: #"(?i)\b(\p{L}+(?: +\p{L}+){1,5})(,? +\1)\b"#)
}
