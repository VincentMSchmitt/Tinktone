import SwiftUI
import UniformTypeIdentifiers

/// Settings → Hardware: what belongs to the mic as a whole. The mic keeps its settings itself, so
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
            Text(firmwareShown(model.otherFirmware, read: model.micFirmware))
            if model.updateState == .updating {
              ProgressView().controlSize(.small).accessibilityLabel("Updating the firmware")
            } else if model.micConnected && model.micUpdateAvailable,
              let version = model.bundledFirmware
            {
              Button("Update to \(version)", action: model.updateMicFirmware)
            }
            if model.updateState != .updating {
              // Flashing again puts the whole firmware back, so nothing is saved on the Mac.
              Menu("Restore") {
                Button(
                  tinktoneRestoreTitle(bundled: model.bundledFirmware),
                  action: model.installTinktoneFirmware
                ).disabled(!model.canInstallTinktone)
                Button("Stock firmware from a file…") {
                  DispatchQueue.main.async { chooseStockFirmware(model) }
                }
              }.fixedSize().disabled(!flashOffered(model.flashState))
                .help("Flash the Tinktone firmware or Teenage Engineering’s firmware onto the mic again")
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
        MicFlashControls(model: model)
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
      MicAnimationSection(model: model)
    }.formStyle(.grouped)
  }
}

/// What Settings → Hardware says about the mic's firmware and its update, or nil.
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

/// The offer to install the Tinktone firmware on a mic with Teenage Engineering's firmware, and
/// what to do while a flash waits or runs. Settings → Hardware and the setup guide's button test show
/// it, so both say the same.
struct MicFlashControls: View {
  @ObservedObject var model: Controller
  var body: some View {
    if let other = model.otherFirmware,
      installOffered(other, canInstall: model.canInstallTinktone, flash: model.flashState)
    {
      Text(otherFirmwareNote(other)).font(.callout).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      Button("Install Tinktone Firmware…", action: model.installTinktoneFirmware)
    }
    if let note = micFlashNote(model.flashState) {
      HStack(alignment: .top, spacing: 10) {
        if case .copying = model.flashState {
          ProgressView().controlSize(.small).accessibilityLabel("Flashing the mic")
        }
        Text(note).font(.callout).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      switch model.flashState {
      case .mismatch:
        HStack {
          Button("Flash Anyway", action: model.flashAnyway)
          Button("Cancel", action: model.cancelFlash)
        }
      case .waiting, .notBack:
        Button("Cancel", action: model.cancelFlash)
      default:
        EmptyView()
      }
    }
  }
}

/// Whether to offer installing the Tinktone firmware: the mic disk is Teenage Engineering's, this
/// build carries the .uf2, and no flash waits or runs. A mic disk named CIRCUITPY is no
/// `OtherFirmware`, so it gets no offer.
func installOffered(_ other: OtherFirmware?, canInstall: Bool, flash: MicFlash.State) -> Bool {
  other != nil && canInstall && flashOffered(flash)
}

/// Whether Settings → Hardware offers to start a flash: no flash is waiting or running.
func flashOffered(_ state: MicFlash.State) -> Bool {
  switch state {
  case .idle, .failed, .refused: return true
  default: return false
  }
}

/// The Firmware row: the other firmware's name while its mic disk is there, else the Tinktone
/// firmware version the mic said last.
func firmwareShown(_ other: OtherFirmware?, read: String?) -> String {
  switch other {
  case .stock: return "Teenage Engineering’s"
  case nil: return read ?? "Not read yet"
  }
}

/// Settings → Hardware → Restore → the Tinktone firmware, by the version this build carries.
func tinktoneRestoreTitle(bundled: String?) -> String {
  bundled.map { "Tinktone firmware " + $0 } ?? "Tinktone firmware"
}

/// Settings → Hardware → Restore → Stock firmware from a file…: picks Teenage Engineering's
/// .uf2.
func chooseStockFirmware(_ model: Controller) {
  let panel = NSOpenPanel()
  panel.title = "Choose Teenage Engineering’s firmware"
  panel.prompt = "Flash"
  panel.allowedContentTypes = [UTType(filenameExtension: "uf2") ?? .data]
  panel.allowsOtherFileTypes = false
  panel.canChooseDirectories = false
  panel.allowsMultipleSelection = false
  if panel.runModal() == .OK, let url = panel.url { model.flashStockFirmware(from: url) }
}
