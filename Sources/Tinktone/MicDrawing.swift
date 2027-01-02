import SwiftUI

/// The mic as drawn in the Buttons tab. Parts can be lit, checked or made to glow, and the Mode
/// and Slot labels become buttons when given an action.
struct MicDrawing: View {
  enum Part: Hashable { case mode, slot, execute, handle, lineOut }
  /// How many mode LEDs are lit, from the top: 0 in mode off, up to 4.
  var mode = 1
  /// The slot, 0 to 3.
  var slot = 0
  var lit: Set<Part> = []
  var checked: Set<Part> = []
  /// Whether the handle is held, however little it is squeezed.
  var held = false
  /// How far the handle is squeezed, 0 released to 1 fully squeezed: fully squeezed, it lies
  /// against the mic, showing only its edge.
  var squeeze = 0.0
  /// What VoiceOver says the mic shows, such as its mode and slot.
  var title = ""
  /// How brightly the handle glows, 0 to 1.
  var glow = 0.0
  /// Whether the drawing follows the mic as it reports itself, many times a second.
  var live = false
  /// Whether the mic has switched itself off: every LED is dark and the drawing is dimmed.
  var asleep = false
  /// How bright each LED is, from 0 to 1, while an animation plays: the mode LEDs top to bottom,
  /// then the slot LEDs. Nil shows the mode and the slot.
  var levels: [Double]?
  var onMode: (() -> Void)?
  var onSlot: (() -> Void)?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  static let orange = Color(red: 0.98, green: 0.33, blue: 0.055)
  private var orange: Color { Self.orange }
  /// Which of the four mode LEDs are lit. Like the slot LEDs they fill up from the top, none in
  /// mode off.
  static func modeLEDs(_ mode: Int) -> [Bool] { (0..<4).map { $0 < mode } }
  /// Which of the four slot LEDs are lit: the mic lights every LED up to the slot's.
  static func slotLEDs(slot: Int) -> [Bool] { (0..<4).map { $0 <= slot } }
  /// How bright the LED `index` from the top is: the mode LEDs are row 0, the slot LEDs row 1.
  private func brightness(_ row: Int, _ index: Int) -> Double {
    if asleep { return 0 }
    if let levels { return levels[row * 4 + index] }
    return (row == 0 ? Self.modeLEDs(mode) : Self.slotLEDs(slot: slot))[index] ? 1 : 0
  }
  /// How long the handle and the buttons take to show a change. Live, the pilot's pitch is read
  /// every 20 ms, so a change is reached within two readings; otherwise it eases.
  static func motionSeconds(live: Bool, reduceMotion: Bool) -> Double {
    live ? 0.04 : reduceMotion ? 0.2 : 0.3
  }
  private var spring: Animation {
    live
      ? .linear(duration: Self.motionSeconds(live: true, reduceMotion: reduceMotion))
      : reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.35, bounce: 0.45)
  }
  private var handleMotion: Animation {
    let seconds = Self.motionSeconds(live: live, reduceMotion: reduceMotion)
    return live ? .linear(duration: seconds) : .easeInOut(duration: seconds)
  }

  private func hardwareLabel(_ label: String, _ color: Color, _ part: Part) -> some View {
    let on = lit.contains(part)
    let done = checked.contains(part)
    return HStack(spacing: 5) {
      RoundedRectangle(cornerRadius: 3).fill(color.gradient).frame(width: 12, height: 24)
        .shadow(
          color: on ? color.opacity(0.9) : .black.opacity(0.33), radius: on ? 6 : 1, y: on ? 0 : 1)
        .scaleEffect(on && !reduceMotion ? 1.15 : 1)
      Rectangle().fill(on ? AnyShapeStyle(color) : AnyShapeStyle(.secondary.opacity(0.55)))
        .frame(width: 13, height: 1)
      Text(label).font(.system(size: 12, weight: on ? .semibold : .medium))
      if done {
        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
          .transition(reduceMotion ? .opacity : .scale(scale: 0.3).combined(with: .opacity))
      }
      Spacer(minLength: 0)
    }.frame(width: 108, height: 36).contentShape(Rectangle())
      .animation(spring, value: on).animation(spring, value: done)
  }
  @ViewBuilder private func hardware(
    _ label: String, _ color: Color, _ part: Part, _ y: CGFloat, _ action: (() -> Void)?
  ) -> some View {
    if let action {
      Button(action: action) { hardwareLabel(label, color, part) }
        .buttonStyle(.plain).position(x: 235, y: y)
    } else {
      hardwareLabel(label, color, part).position(x: 235, y: y)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label + " button")
        .accessibilityValue(checked.contains(part) ? "Detected" : lit.contains(part) ? "Lit" : "")
    }
  }

  var body: some View {
    ZStack(alignment: .topLeading) {
      RoundedRectangle(cornerRadius: 7).fill(orange.gradient).frame(width: 48, height: 132)
        .brightness(0.12 * glow)
        .shadow(color: orange.opacity(0.9 * glow), radius: 14 * glow)
        .rotationEffect(.degrees(-17 * (1 - squeeze))).offset(x: 14 + 19 * squeeze, y: 24)
        .animation(handleMotion, value: squeeze)
        .accessibilityHidden(true)
      VStack(spacing: 0) {
        Canvas { context, size in
          for row in 0..<12 {
            for col in 0..<13 where col < 10 || col == 12 {
              let rect = CGRect(x: 3 + col * 11, y: 3 + row * 11, width: 8, height: 8)
              context.fill(Path(ellipseIn: rect), with: .color(Color(white: 0.13)))
            }
          }
        }.frame(width: 142, height: 132).background(Color(red: 0.43, green: 0.47, blue: 0.49))
        ZStack(alignment: .topLeading) {
          Rectangle().fill(Color(white: 0.91))
          Text("MIC").font(.system(size: 25, weight: .light)).foregroundStyle(.black).offset(
            x: 16, y: 12)
          Text("FX").font(.system(size: 12, weight: .bold)).foregroundStyle(orange).offset(
            x: 65, y: 13)
          Text("EP–2350").foregroundStyle(Color(white: 0.32)).font(
            .system(size: 10, design: .monospaced)
          ).offset(x: 16, y: 69)
        }.frame(width: 142, height: 96)
      }.clipShape(RoundedRectangle(cornerRadius: 5)).shadow(
        color: .black.opacity(0.2), radius: 5, y: 4
      ).offset(x: 39, y: 10)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Mic")
        .accessibilityValue(asleep ? "Asleep" : title + (held ? ", handle held" : ""))
      ForEach(0..<2, id: \.self) { row in
        VStack(spacing: 3) {
          ForEach(0..<4, id: \.self) { index in
            Circle().fill(Color(white: 0.25))
              .overlay {
                Circle().fill(row == 0 ? orange : .white).opacity(brightness(row, index))
              }.frame(width: 8, height: 8)
          }
        }.position(x: 157, y: row == 0 ? 44 : 101).accessibilityHidden(true)
      }
      RoundedRectangle(cornerRadius: 3).fill(Color(white: 0.24)).frame(width: 22, height: 20)
        .overlay {
          if lit.contains(.lineOut) {
            RoundedRectangle(cornerRadius: 6).stroke(Color.accentColor, lineWidth: 2)
              .padding(-5)
              .phaseAnimator([false, true]) { ring, out in
                ring.scaleEffect(out && !reduceMotion ? 1.25 : 1).opacity(out ? 0.35 : 1)
              } animation: { _ in .easeInOut(duration: 0.9) }
          }
        }
        .offset(x: 99, y: 238)
        .accessibilityElement()
        .accessibilityLabel("Line-out jack")
        .accessibilityHidden(!lit.contains(.lineOut))
      Rectangle().fill(Color(white: 0.32)).frame(width: 8, height: 17).offset(x: 106, y: 258)
        .accessibilityHidden(true)
      if lit.contains(.lineOut) {
        HStack(spacing: 5) {
          Rectangle().fill(Color.accentColor).frame(width: 40, height: 1)
          Text("Line out").font(.system(size: 12, weight: .semibold))
        }.offset(x: 127, y: 240).transition(.opacity).accessibilityHidden(true)
      }
      hardware("Mode", orange, .mode, 44, onMode)
      hardware("Slot", .white, .slot, 101, onSlot)
      hardware("Execute", Color(white: 0.72), .execute, 186, nil)
    }.frame(width: 290, height: 280)
      .saturation(asleep ? 0.2 : 1).opacity(asleep ? 0.55 : 1)
      .animation(.easeInOut(duration: 0.3), value: asleep)
  }
}

extension MicDrawing {
  /// The mic as the Tinktone firmware reports it: its mode and slot, the buttons held down, and
  /// the handle, held while the pilot is heard and squeezed as far as the pilot's pitch says
  /// (`position`, 0 to 255), which is newer than the message's. Asleep, nothing on it is lit or
  /// held.
  init(live message: MicMessage, held: Bool, position: Int, asleep: Bool = false) {
    let held = held && !asleep
    let parts: [MicMessage.Control: Part] = [.mode: .mode, .slot: .slot, .execute: .execute]
    self.init(
      mode: message.mode, slot: message.slot - 1,
      lit: asleep ? [] : Set(message.down.compactMap { parts[$0] }),
      held: held, squeeze: held ? Double(position) / 255 : 0,
      title: (message.mode == 0 ? "Mode off" : "Mode " + String(message.mode))
        + ", slot " + String(message.slot), live: true, asleep: asleep)
  }
}
