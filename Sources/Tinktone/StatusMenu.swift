import SwiftUI

/// The top of the status bar menu: the app, whether it listens with a switch for it, and the last
/// dictation with a button that copies it.
struct StatusMenuHeader: View {
  @ObservedObject var model: Controller
  /// Puts text on the clipboard; tests replace it.
  var copy: (String) -> Void = copyText
  @State private var copied = false
  /// As wide as the menu, so the copy button sits at its right edge.
  static let width: CGFloat = 290

  /// What the line next to the dot says: whether Tinktone listens, or what keeps it from it.
  static func text(_ status: ListeningState) -> String {
    status == .paused ? "Not listening" : status.rawValue
  }
  /// Green while listening, red while not.
  static func color(_ status: ListeningState) -> NSColor {
    status == .listening ? .systemGreen : .systemRed
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 10) {
        Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 38, height: 38)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 2) {
          Text("Tinktone").font(.system(size: 13, weight: .semibold))
          HStack(spacing: 5) {
            Circle().fill(Color(nsColor: Self.color(model.status))).frame(width: 8, height: 8)
              .accessibilityHidden(true)
            Text(Self.text(model.status)).font(.system(size: 11)).foregroundStyle(.secondary)
          }
        }.accessibilityElement(children: .combine)
        Spacer(minLength: 0)
        Toggle("Listen", isOn: Binding(
          get: { model.enabled }, set: { model.set("enabled", $0) }
        )).toggleStyle(MenuSwitch()).disabled(model.readonly)
          .help(model.enabled ? "Pause listening" : "Resume listening")
      }
      Divider()
      HStack(spacing: 8) {
        VStack(alignment: .leading, spacing: 2) {
          Text("Last dictation").font(.system(size: 11)).foregroundStyle(.secondary)
          Text(model.lastDictation ?? "None yet").font(.system(size: 12)).lineLimit(3)
            .foregroundStyle(model.lastDictation == nil ? .secondary : .primary)
          if let problem = model.problem {
            Text(problem).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
              .padding(.top, 2)
          }
        }.frame(maxWidth: .infinity, alignment: .leading)
        Button {
          guard let text = model.lastDictation else { return }
          copy(text)
          copied = true
        } label: {
          Image(systemName: copied ? "checkmark" : "document.on.document")
            .font(.system(size: 13)).frame(width: 24, height: 24).contentShape(Rectangle())
        }.buttonStyle(.borderless).disabled(model.lastDictation == nil)
          .help("Copy the last dictation")
          .accessibilityLabel(copied ? "Copied" : "Copy the last dictation")
          // The checkmark stays for a moment, then the button copies again.
          .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(1.5))
            copied = false
          }
      }
      // The menu adds about 5 points before its next line, so the text sits midway between both.
    }.padding(.horizontal, 14).padding(.top, 6).padding(.bottom, 3)
      .frame(width: Self.width, alignment: .leading)
      .fixedSize(horizontal: false, vertical: true)
  }
}

/// A switch for a menu. macOS's own switch turns gray in a window that isn't active, and a menu's
/// window may not be, so this one is drawn here and stays green while it is on.
struct MenuSwitch: ToggleStyle {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.isEnabled) private var isEnabled
  func makeBody(configuration: Configuration) -> some View {
    let on = configuration.isOn
    Button {
      withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) { configuration.isOn.toggle() }
    } label: {
      Capsule().fill(on ? AnyShapeStyle(Color.green) : AnyShapeStyle(.primary.opacity(0.18)))
        .frame(width: 44, height: 20)
        .overlay(alignment: on ? .trailing : .leading) {
          Capsule().fill(.white).frame(width: 26, height: 16).padding(2)
            .shadow(color: .black.opacity(0.2), radius: 1, y: 0.5)
        }.contentShape(Capsule())
    }.buttonStyle(.plain).opacity(isEnabled ? 1 : 0.5)
      .accessibilityRepresentation {
        Toggle(isOn: configuration.$isOn) { configuration.label }
      }
  }
}

func copyText(_ text: String) {
  NSPasteboard.general.clearContents()
  NSPasteboard.general.setString(text, forType: .string)
}

/// The waveform that moves in the status bar while dictating. A status bar button can't animate
/// its own image, so this view lies over it and leaves the clicks to the button.
final class DictatingIcon: NSImageView {
  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  /// Shows `image` and starts Apple's variable color animation, unless Reduce Motion is on.
  func play(
    _ image: NSImage?,
    reduceMotion: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
  ) {
    self.image = image
    isHidden = false
    if !reduceMotion { addSymbolEffect(.variableColor.iterative, options: .repeating) }
  }
  func stop() {
    removeAllSymbolEffects(options: .default, animated: false)
    isHidden = true
  }
}
