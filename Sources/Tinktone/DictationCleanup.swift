import Foundation

enum DictationCleanup: String, CaseIterable {
  case verbatim
  case natural
  case intelligent

  func process(_ text: String, locale: String) -> String {
    guard self == .natural else { return text }
    let expression: NSRegularExpression
    switch Locale(identifier: locale).language.languageCode?.identifier {
    case "en": expression = Self.english
    case "de": expression = Self.german
    default: return text
    }

    // Work on original ranges. Only change whitespace and punctuation touching a
    // hesitation, so unrelated formatting, identifiers and repeated words survive.
    let range = NSRange(text.startIndex..., in: text)
    let protected = Self.quoted.matches(in: text, range: range)
    var output = ""
    var cursor = text.startIndex
    for match in expression.matches(in: text, range: range) {
      guard !protected.contains(where: { NSIntersectionRange($0.range, match.range).length > 0 }),
        let span = Range(match.range, in: text)
      else { continue }
      output += text[cursor..<span.lowerBound]
      cursor = span.upperBound
      if let punctuation = Range(match.range(at: 1), in: text),
        !output.isEmpty, output.last.map({ !".!?".contains($0) }) == true
      {
        output += text[punctuation]
      }
      if !output.isEmpty, cursor < text.endIndex, !text[cursor].isWhitespace {
        output += " "
      }
    }
    output += text[cursor...]
    return output
  }

  // Match whole words only. Explicit casing keeps all-caps acronyms intact.
  private static let english = hesitations(#"(?:[Uu]m|[Uu]h)"#)
  private static let german = hesitations(#"(?:[Ää]hm?)"#)

  private static func hesitations(_ word: String) -> NSRegularExpression {
    try! NSRegularExpression(
      pattern: #"(?:^|,?[ \t]+)"# + word + #"(?:,?[ \t]+"# + word
        + #")*(?:,|([.!?]))?(?=\s|$)[ \t]*"#)
  }

  /// Respect literal examples, including German quotation marks and code spans.
  static let quoted = try! NSRegularExpression(
    pattern: #"`[^`]*`|"[^"]*"|“[^”]*”|„[^“]*“|«[^»]*»|‘[^’]*’|(?<!\w)'[^']*'(?!\w)"#)
}
