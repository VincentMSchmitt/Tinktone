import SwiftUI

/// The Mic tab. While it is in front, it listens to the mic instead of firing actions: the
/// drawing follows the mic, and Execute selects the slot it was pressed in.
struct ButtonPanel: View {
  @ObservedObject var model: Controller
  @Environment(\.appearsActive) private var appearsActive
  private var slot: Int { model.selectedSlot }
  private var bank: Int { slot / slotsPerMode }
  private func select(_ index: Int) {
    model.cancelRecording()
    model.selectedSlot = index
  }
  @ViewBuilder private var hint: some View {
    if model.connection != .listening {
      Label("Not listening to the mic · " + model.connection.rawValue, systemImage: "waveform.slash")
    } else if model.micAsleep {
      Label(
        "The mic is asleep. Fully squeeze the handle to wake it.", systemImage: "moon.zzz.fill")
    } else if model.micMessage?.mode == 0 {
      Label(
        "No mode LED is lit, so the mic sends no shortcuts. Press Mode to choose mode 1. Update the "
          + "mic’s firmware in Settings → Hardware, and a mode is always selected.",
        systemImage: "exclamationmark.triangle.fill")
    } else if model.micMessage != nil {
      Label(
        "The drawing follows the mic. Press Execute to select its mode and slot here. While this "
          + "tab is in front, the mic sends no shortcuts or dictation.", systemImage: "waveform")
    } else {
      Label(
        "Press a button on the mic to show it here. The mic needs the Tinktone firmware.",
        systemImage: "waveform")
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 15) {
      Picker(
        "Mode",
        selection: Binding(
          get: { bank }, set: { select($0 * slotsPerMode + slot % slotsPerMode) })
      ) {
        ForEach(0..<modes, id: \.self) { Text("Mode " + String($0 + 1)).tag($0) }
      }.labelsHidden().pickerStyle(.segmented).frame(width: 320).frame(maxWidth: .infinity)
      HStack(spacing: 12) {
        if let message = model.micMessage {
          MicDrawing(
            live: message, held: model.handleHeld, position: model.handlePosition,
            asleep: model.micAsleep)
        } else {
          MicDrawing(
            mode: bank + 1, slot: slot % slotsPerMode, title: slotTitle(slot),
            onMode: { select((slot + slotsPerMode) % (modes * slotsPerMode)) },
            onSlot: { select(bank * slotsPerMode + (slot + 1) % slotsPerMode) })
        }
        GroupBox {
          VStack(spacing: 9) {
            ForEach(0..<4, id: \.self) { i in
              let index = bank * slotsPerMode + i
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
      hint.font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }.padding(24).onAppear {
      model.buttonsTabShown = true
    }.onDisappear {
      model.buttonsTabShown = false
      model.cancelRecording()
    }.onChange(of: appearsActive, initial: true) { _, active in
      model.buttonsTabActive = active
    }
  }
}
