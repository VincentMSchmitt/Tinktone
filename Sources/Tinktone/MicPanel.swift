import SwiftUI

/// Settings → Mic: what belongs to the mic as a whole. The mic keeps its settings itself, so
/// they change only while its USB cable is plugged in; otherwise the tab shows what the mic
/// said last.
struct MicPanel: View {
  @ObservedObject var model: Controller
  /// The picker's tag while the mic's sleep time hasn't been read yet.
  private let notRead = -1
  var body: some View {
    Form {
      Section("Mic") {
        LabeledContent("Firmware", value: model.micFirmware ?? "Not read yet")
        Picker(selection: Binding(
          get: { model.micSleepShown ?? notRead },
          set: { if $0 != notRead { model.setMicSleepAfter($0) } }
        )) {
          if model.micSleepShown == nil { Text("Not read yet").tag(notRead) }
          ForEach(sleepAfterChoices(current: model.micSleepShown), id: \.self) {
            Text(sleepAfterTitle($0)).tag($0)
          }
        } label: {
          VStack(alignment: .leading, spacing: 3) {
            Text("Switch off after")
            Text(
              "On batteries, when the mic goes unused. With USB connected to a computer it stays on."
            ).font(.callout).foregroundStyle(.secondary)
          }
        }.disabled(!model.micConnected)
        if let note = micSettingNote(
          connected: model.micConnected, protocolVersion: model.micProtocol)
        {
          Text(note).font(.callout).foregroundStyle(.secondary)
        }
      }
    }.formStyle(.grouped)
  }
}
