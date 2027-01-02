import SwiftUI

/// The two moments the mic plays an animation on its LEDs, by the names of their settings on the
/// settings port (docs/mic-settings.md).
enum MicMoment: String, CaseIterable {
  case switchingOff = "switch_off_animation"
  case switchingOn = "switch_on_animation"

  var title: String { self == .switchingOff ? "Switching off" : "Switching on" }
  var detail: String {
    self == .switchingOff
      ? "When the mic goes to sleep, or switches off after a firmware update."
      : "When you fully squeeze the handle to switch the mic on."
  }
  /// Where the config keeps what the mic said last.
  var configKey: String { "mic_" + rawValue }
}

/// An animation the mic can play on its LEDs, by its name on the settings port. The same ones as
/// in firmware/animations.py, so Settings → Hardware shows what the mic plays; one fixture checks both.
enum MicAnimation: String, CaseIterable {
  case none, band, comet
  case thereAndBack = "there_and_back"
  case twoBands = "two_bands"
  case bloom
  case oldTV = "old_tv"
  case breath, heartbeat
  case fillAndDrain = "fill_and_drain"
  case drops, sparkle, handover

  var title: String {
    switch self {
    case .none: "None"
    case .band: "Band"
    case .comet: "Comet"
    case .thereAndBack: "There and Back"
    case .twoBands: "Two Bands"
    case .bloom: "Bloom"
    case .oldTV: "Old TV"
    case .breath: "Breath"
    case .heartbeat: "Heartbeat"
    case .fillAndDrain: "Fill and Drain"
    case .drops: "Drops"
    case .sparkle: "Sparkle"
    case .handover: "Handover"
    }
  }

  /// How long it takes, in seconds.
  var length: Double {
    switch self {
    case .none: 0
    case .oldTV: 1
    case .heartbeat: 1.3
    case .comet, .twoBands: 1.4
    case .bloom: 1.6
    case .handover: 1.8
    case .band, .fillAndDrain: 2
    case .sparkle: 2.2
    case .thereAndBack: 2.4
    case .breath: 2.6
    case .drops: 3.4
    }
  }

  /// How bright each LED is, from 0 to 1, `elapsed` seconds into the animation: the mode LEDs top
  /// to bottom, then the slot LEDs top to bottom.
  func levels(at elapsed: Double) -> [Double] {
    guard length > 0 else { return Array(repeating: 0, count: 8) }
    let share = Self.clamp(elapsed / length)
    return (0..<8).map { Self.clamp(level($0, share)) }
  }

  private func level(_ led: Int, _ p: Double) -> Double {
    let place = Double(led)
    let fromMiddle = abs(place - 3.5)
    switch self {
    case .none: return 0
    case .band: return Self.band(place, -1 + 9 * p)
    case .comet:
      let behind = -1 + 13 * p - place
      return behind < 0 ? Self.clamp(1 + behind) : Self.clamp(1 - behind / 4.5)
    case .thereAndBack: return Self.band(place, -1.3 + 9.3 * sin(.pi * p), width: 1.3)
    case .twoBands: return Self.band(Double(led % 4), -1 + 5 * p)
    case .bloom: return Self.ease(p * 9 - fromMiddle) * (1 - Self.ease((p - 0.6) / 0.4))
    case .oldTV:
      let half = (1 - Self.clamp((p - 0.3) / 0.45)) * 4.5
      return Self.ease(p / 0.15) * Self.ease(half - fromMiddle + 1)
        * (1 - Self.ease((p - 0.75) / 0.25))
    case .breath: return Self.swell(p, 0, 1)
    case .heartbeat: return Self.swell(p, 0, 0.32) + 0.55 * Self.swell(p, 0.36, 0.85)
    case .fillAndDrain:
      return p < 0.5 ? Self.ease(p * 18 - place) : 1 - Self.ease((p - 0.5) * 18 - place)
    case .drops:
      // Each light falls to the one below it, so the falls get shorter: 8 + 7 + … + 1 = 36 steps.
      var falling = p / 0.85 * 36
      var landed = 0
      while landed < 8 && falling >= Double(8 - landed) {
        falling -= Double(8 - landed)
        landed += 1
      }
      let resting = 7 - led < landed ? 1.0 : 0
      let light = landed < 8 ? max(resting, Self.band(place, falling - 1)) : resting
      return light * (1 - Self.ease((p - 0.85) / 0.15))
    case .sparkle:
      let order = [3.0, 0, 6, 2, 5, 1, 7, 4][led] / 7
      let first = order * 0.45
      let second = 0.4 + (order * 3).truncatingRemainder(dividingBy: 1) * 0.35
      return max(
        Self.swell(p, first, first + 0.25), 0.8 * Self.swell(p, second, second + 0.25))
    case .handover: return led < 4 ? Self.swell(p, 0, 0.62) : Self.swell(p, 0.38, 1)
    }
  }

  private static func clamp(_ x: Double) -> Double { min(1, max(0, x)) }
  private static func ease(_ x: Double) -> Double {
    let x = clamp(x)
    return x * x * (3 - 2 * x)
  }
  private static func band(_ place: Double, _ middle: Double, width: Double = 1) -> Double {
    clamp(1 - abs(place - middle) / width)
  }
  /// Up and down again between `start` and `end`.
  private static func swell(_ p: Double, _ start: Double, _ end: Double) -> Double {
    guard p >= start && p <= end else { return 0 }
    let wave = sin(.pi * (p - start) / (end - start))
    return wave * wave
  }
}

/// The LED animations in Settings → Hardware: for each moment a picker that plays the animation under
/// the pointer on a drawing of the mic, and a play button that shows the chosen one. Both open a
/// popover, so the drawing takes no room while it isn't needed.
struct MicAnimationSection: View {
  @ObservedObject var model: Controller
  private enum Popover: Equatable { case choices(MicMoment), preview(MicMoment) }
  /// The popover that is open. Only one is at a time.
  @State private var open: Popover?

  private func isOpen(_ popover: Popover) -> Binding<Bool> {
    Binding(get: { open == popover }, set: { if !$0 && open == popover { open = nil } })
  }

  var body: some View {
    Section("LED animations") {
      ForEach(MicMoment.allCases, id: \.self, content: row)
      if let note = micSettingNote(
        connected: model.micConnected, protocolVersion: model.micProtocol,
        needs: micAnimationProtocol)
      {
        Text(note).font(.callout).foregroundStyle(.secondary)
      }
    }
  }

  private func row(_ moment: MicMoment) -> some View {
    let shown = model.micAnimationShown(moment)
    return LabeledContent {
      HStack(spacing: 8) {
        // A menu doesn't say which item the pointer is over, so the choices are in a popover.
        Button {
          open = .choices(moment)
        } label: {
          HStack(spacing: 8) {
            Text(shown?.title ?? "Not read yet")
            Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold))
              .frame(width: 20, height: 20).background(.quaternary, in: Circle())
          }.foregroundStyle(Color.primary).contentShape(Rectangle())
        }.buttonStyle(.plain)
          .disabled(!model.micConnected || (model.micProtocol ?? 0) < micAnimationProtocol)
          .accessibilityLabel(moment.title).accessibilityValue(shown?.title ?? "Not read yet")
          .popover(isPresented: isOpen(.choices(moment)), arrowEdge: .trailing) {
            MicAnimationChoices(chosen: shown) {
              model.setMicAnimation($0, for: moment)
              open = nil
            }
          }
        Button {
          open = .preview(moment)
        } label: {
          Image(systemName: "play.fill")
        }.buttonStyle(.borderless).disabled(shown == nil || shown == MicAnimation.none)
          .help("Show this animation").accessibilityLabel("Show " + moment.title)
          .popover(isPresented: isOpen(.preview(moment)), arrowEdge: .trailing) {
            if let shown { MicAnimationPreview(animation: shown).padding(16) }
          }
      }
    } label: {
      VStack(alignment: .leading, spacing: 3) {
        Text(moment.title)
        Text(moment.detail).font(.callout).foregroundStyle(.secondary)
      }
    }
  }
}

/// The animations to choose from, next to the mic, which plays the one under the pointer. The
/// arrow keys move through them and Return chooses.
struct MicAnimationChoices: View {
  let chosen: MicAnimation?
  let choose: (MicAnimation) -> Void
  /// The animation that is highlighted and plays: the chosen one until the pointer or a key moves.
  @State private var current: MicAnimation
  @FocusState private var focused: Bool

  init(chosen: MicAnimation?, choose: @escaping (MicAnimation) -> Void) {
    self.chosen = chosen
    self.choose = choose
    _current = State(initialValue: chosen ?? .none)
  }

  /// The animation `step` places further down the list, or the one at its end.
  static func moved(_ current: MicAnimation, by step: Int) -> MicAnimation {
    let all = MicAnimation.allCases
    let place = (all.firstIndex(of: current) ?? 0) + step
    return all[min(max(place, 0), all.count - 1)]
  }

  var body: some View {
    HStack(spacing: 12) {
      VStack(alignment: .leading, spacing: 0) {
        ForEach(MicAnimation.allCases, id: \.self, content: item)
      }.frame(width: 150)
        .focusable().focusEffectDisabled().focused($focused)
        .onKeyPress(.upArrow) { move(-1) }
        .onKeyPress(.downArrow) { move(1) }
        .onKeyPress(.return) {
          choose(current)
          return .handled
        }
      Divider()
      MicAnimationPreview(animation: current)
    }.padding(12).fixedSize()
      .onAppear { focused = true }
  }

  private func move(_ step: Int) -> KeyPress.Result {
    current = Self.moved(current, by: step)
    return .handled
  }

  private func item(_ animation: MicAnimation) -> some View {
    let highlighted = animation == current
    return Button {
      choose(animation)
    } label: {
      HStack(spacing: 6) {
        Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold))
          .opacity(animation == chosen ? 1 : 0)
        Text(animation.title)
        Spacer(minLength: 0)
      }.padding(.horizontal, 8).frame(height: 24)
        .foregroundStyle(Color(nsColor: highlighted ? .alternateSelectedControlTextColor : .labelColor))
        .background(
          highlighted ? Color(nsColor: .selectedContentBackgroundColor) : .clear,
          in: .rect(cornerRadius: 6))
        .contentShape(Rectangle())
    }.buttonStyle(.plain).focusable(false)
      .onHover { if $0 { current = animation } }
      .accessibilityAddTraits(animation == chosen ? .isSelected : [])
  }
}

/// The mic playing an animation over and over while it is shown, at the drawing's own size, so it
/// stays sharp.
struct MicAnimationPreview: View {
  let animation: MicAnimation
  @State private var start = Date()
  /// How long the LEDs stay dark before the animation plays again, in seconds.
  static let rest = 0.8
  /// How far into the animation the preview is, `elapsed` seconds after it started.
  static func time(_ elapsed: Double, length: Double) -> Double {
    min(max(0, elapsed).truncatingRemainder(dividingBy: length + rest), length)
  }

  var body: some View {
    TimelineView(.animation(paused: animation == .none)) { context in
      MicDrawing(
        levels: animation.levels(
          at: Self.time(context.date.timeIntervalSince(start), length: animation.length)))
    }
    .onChange(of: animation) { start = Date() }
    .allowsHitTesting(false)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(
      animation == .none ? "The mic with its LEDs dark" : animation.title + " playing on the mic")
  }
}
