import SwiftUI

struct ButtonPanel: View {
  @ObservedObject var model: Controller
  private var slot: Int { model.selectedSlot }
  private var bank: Int { slot / 4 }
  private let orange = Color(red: 0.98, green: 0.33, blue: 0.055)
  private func select(_ index: Int) {
    model.cancelRecording()
    model.selectedSlot = index
  }
  private func hardwareLabel(_ label: String, _ color: Color) -> some View {
    HStack(spacing: 5) {
      RoundedRectangle(cornerRadius: 3).fill(color.gradient).frame(width: 12, height: 24).shadow(
        radius: 1, y: 1)
      Rectangle().fill(.secondary.opacity(0.55)).frame(width: 13, height: 1)
      Text(label).font(.system(size: 12, weight: .medium))
      Spacer(minLength: 0)
    }.frame(width: 108, height: 36).contentShape(Rectangle())
  }
  private func hardware(
    _ label: String, _ color: Color, _ y: CGFloat, _ action: @escaping () -> Void
  ) -> some View {
    Button(action: action) { hardwareLabel(label, color) }
      .buttonStyle(.plain).position(x: 235, y: y)
  }
  private var mic: some View {
    ZStack(alignment: .topLeading) {
      RoundedRectangle(cornerRadius: 7).fill(orange.gradient).frame(width: 48, height: 132)
        .rotationEffect(.degrees(-17)).offset(x: 14, y: 24)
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
      ForEach(0..<2, id: \.self) { row in
        VStack(spacing: 3) {
          ForEach(0..<4, id: \.self) { index in
            Circle().fill(
              row == 0
                ? (bank == 1 && index == 0 ? orange : Color(white: 0.25))
                : (index == slot % 4 ? Color.white : Color(white: 0.25))
            ).frame(width: 8, height: 8)
          }
        }.position(x: 157, y: row == 0 ? 44 : 101)
      }
      RoundedRectangle(cornerRadius: 3).fill(Color(white: 0.24)).frame(width: 22, height: 20)
        .offset(x: 99, y: 238)
      Rectangle().fill(Color(white: 0.32)).frame(width: 8, height: 17).offset(x: 106, y: 258)
      hardware("Mode", orange, 44) { select((slot + 4) % 8) }
      hardware("Slot", .white, 101) { select(bank * 4 + (slot + 1) % 4) }
      hardwareLabel("Execute", Color(white: 0.72))
        .position(x: 235, y: 186)
        .allowsHitTesting(false)
    }.frame(width: 290, height: 280)
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 15) {
      Picker("Mode", selection: Binding(get: { bank }, set: { select($0 * 4 + slot % 4) })) {
        Text("Mode A").tag(0)
        Text("Mode B").tag(1)
      }.labelsHidden().pickerStyle(.segmented).frame(width: 210).frame(maxWidth: .infinity)
      HStack(spacing: 12) {
        mic
        GroupBox {
          VStack(spacing: 9) {
            ForEach(0..<4, id: \.self) { i in
              let index = bank * 4 + i
              let name = actionTitle(model.mapping(index))
              let listening = model.recordingSlot == index
              HStack {
                Button {
                  select(index)
                } label: {
                  HStack(spacing: 5) {
                    Image(systemName: slot == index ? "checkmark.circle.fill" : "circle")
                      .foregroundStyle(slot == index ? Color.accentColor : Color.secondary)
                    Text("Slot " + String(i + 1)).fixedSize()
                  }
                }.buttonStyle(.plain).help("Select this slot for editing")
                Spacer()
                let action = model.mapping(index)
                if action.hasPrefix("type:") && !listening {
                  TextField(
                    "Text + Enter",
                    text: Binding(
                      get: { String(model.mapping(index).dropFirst(5)) },
                      set: { model.assign("type:" + $0, to: index) }
                    )
                  ).textFieldStyle(.roundedBorder).frame(width: 126)
                    .help("Send this text followed by Return")
                } else {
                  Button {
                    if listening { model.cancelRecording() } else { model.record(index) }
                  } label: {
                    Text(listening ? "Press keys…" : name)
                      .lineLimit(1).truncationMode(.middle).frame(width: 104)
                  }.buttonStyle(.bordered).controlSize(.large)
                    .accessibilityLabel("Slot " + String(i + 1) + ", " + name)
                    .help(
                      listening ? "Click to cancel" : "Record a shortcut for slot " + String(i + 1))
                }
                Menu {
                  Button(listening ? "Cancel Recording" : "Record Shortcut") {
                    if listening { model.cancelRecording() } else { model.record(index) }
                  }
                  Button("Text + Enter") {
                    select(index)
                    if !action.hasPrefix("type:") { model.assign("type:", to: index) }
                  }
                  Button("Double Escape") {
                    select(index)
                    model.assign("esc_esc", to: index)
                  }
                  Divider()
                  Button("Restore Default") {
                    select(index)
                    model.assign(defaults[index], to: index)
                  }
                  .disabled(action == defaults[index])
                  Button("Clear Slot") {
                    select(index)
                    model.assign("noop", to: index)
                  }
                  .disabled(action == "noop")
                } label: {
                  Image(systemName: "ellipsis.circle").font(.title3).frame(width: 22, height: 26)
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                  .accessibilityLabel("Actions for slot " + String(i + 1))
                  .help("Change or clear slot " + String(i + 1))
              }.frame(height: 34).padding(.horizontal, 6)
              if i < 3 { Divider() }
            }
          }.padding(.vertical, 8)
        }
      }
    }.padding(24).onDisappear {
      model.cancelRecording()
    }
  }
}
