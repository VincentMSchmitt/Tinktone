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
        LabeledContent("Firmware") {
          HStack(spacing: 10) {
            Text(model.micFirmware ?? "Not read yet")
            if model.updateState == .updating {
              ProgressView().controlSize(.small).accessibilityLabel("Updating the firmware")
            } else if model.micConnected && model.micUpdateAvailable,
              let version = model.bundledFirmware
            {
              Button("Update to \(version)", action: model.updateMicFirmware)
            }
          }
        }
        if let note = micFirmwareNote(
          state: model.updateState, connected: model.micConnected,
          available: model.micUpdateAvailable, bundled: model.bundledFirmware)
        {
          Text(note).font(.callout).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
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

/// What Settings → Mic says about the mic's firmware and its update, or nil.
func micFirmwareNote(
  state: FirmwareUpdate.State, connected: Bool, available: Bool, bundled: String?
) -> String? {
  switch state {
  case .updating: return "Updating the firmware…"
  case .squeeze: return "Fully squeeze the handle to switch the mic on."
  case .failed(let reason): return "The update failed. " + reason
  case .idle:
    guard available, let bundled else { return nil }
    return connected
      ? "Tinktone has firmware \(bundled) for the mic."
      : "Plug in the mic’s USB cable to update its firmware to \(bundled)."
  }
}
