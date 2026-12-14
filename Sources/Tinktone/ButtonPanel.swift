import SwiftUI

struct ButtonPanel: View {
  @ObservedObject var model: Controller
  private var slot: Int { model.selectedSlot }
  private var bank: Int { slot / 4 }
  private func select(_ index: Int) {
    model.cancelRecording()
    model.selectedSlot = index
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 15) {
      Picker("Mode", selection: Binding(get: { bank }, set: { select($0 * 4 + slot % 4) })) {
        Text("Mode A").tag(0)
        Text("Mode B").tag(1)
      }.labelsHidden().pickerStyle(.segmented).frame(width: 210).frame(maxWidth: .infinity)
      HStack(spacing: 12) {
        MicDrawing(
          bank: bank, slot: slot % 4, onMode: { select((slot + 4) % 8) },
          onSlot: { select(bank * 4 + (slot + 1) % 4) })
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
