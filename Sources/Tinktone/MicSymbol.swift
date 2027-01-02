import AppKit

/// Tinktone's own SF Symbols of the FX MIC, from `packaging/Symbols.xcassets`. Only a build with
/// Xcode has them (ADR 11); without them, Apple's microphone stands in.
enum MicSymbol: String, CaseIterable {
  case filled = "fxmic.fill"
  case slashed = "fxmic.slash.fill"
  case outline = "fxmic"

  /// Apple's symbol for a build without ours.
  var standIn: String {
    switch self {
    case .filled: return "mic.fill"
    case .slashed: return "mic.slash.fill"
    case .outline: return "mic"
    }
  }
  /// The symbol as a template, so it follows the light and dark look. VoiceOver says `description`.
  func image(_ description: String?, in bundle: Bundle = .main) -> NSImage? {
    guard let image = bundle.image(forResource: rawValue)?.copy() as? NSImage else {
      return NSImage(systemSymbolName: standIn, accessibilityDescription: description)
    }
    image.accessibilityDescription = description
    image.isTemplate = true
    return image
  }
}

/// What the status bar shows: the slashed mic while listening is paused, Apple's waveform while
/// dictating, else the mic.
enum StatusIcon: Equatable {
  case mic, paused, dictating
  init(enabled: Bool, dictating: Bool) {
    self = !enabled ? .paused : dictating ? .dictating : .mic
  }
  func image(in bundle: Bundle = .main) -> NSImage? {
    switch self {
    case .mic: return MicSymbol.filled.image("Tinktone", in: bundle)
    case .paused: return MicSymbol.slashed.image("Listening paused", in: bundle)
    case .dictating:
      return NSImage(systemSymbolName: "waveform", accessibilityDescription: "Tinktone")
    }
  }
}
