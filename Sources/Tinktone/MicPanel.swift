import SwiftUI
import UniformTypeIdentifiers

/// Settings → Mic: what belongs to the mic as a whole. The mic keeps its settings itself, so
/// they change only while its USB cable is plugged in; otherwise the tab shows what the mic
/// said last.
struct MicPanel: View {
  @ObservedObject var model: Controller
  /// The picker's tag while the mic's sleep time hasn't been read yet.
  private let notRead = -1
  /// The Restore sheet. The panel is the root of its window, so it keeps this object.
  @ObservedObject var restore = RestoreChoice()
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
              Button("Restore…") {
                model.refreshRestorePoints()
                restore.chosen = model.restorePoints.first?.folder
                restore.shown = true
              }.disabled(!flashOffered(model.flashState))
                .help("Put the mic’s files from before an earlier update back, or the stock firmware")
            }
          }
        }
        if let note = micFirmwareNote(
          state: model.updateState, connected: model.micConnected,
          available: model.micUpdateAvailable, bundled: model.bundledFirmware,
          restoring: model.restoringFirmware)
        {
          Text(note).font(.callout).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        if let other = model.otherFirmware, model.canInstallTinktone,
          flashOffered(model.flashState)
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
      .onAppear(perform: model.refreshRestorePoints)
      .sheet(isPresented: $restore.shown) { RestoreSheet(model: model, restore: restore) }
  }
}

/// Whether the Restore sheet is shown, and the restore point picked in it.
final class RestoreChoice: ObservableObject {
  @Published var shown = false
  @Published var chosen: URL?
}

/// Settings → Mic → Restore: picks a backup of the mic's files to put back.
struct RestoreSheet: View {
  @ObservedObject var model: Controller
  @ObservedObject var restore: RestoreChoice
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("Restore the Mic’s Firmware").font(.headline)
      Text(
        "Tinktone backs up the mic’s files before every update and restore. Pick the files to put back. The files on the mic now are backed up first."
      ).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      if model.restorePoints.isEmpty {
        Text("No restore points yet.").foregroundStyle(.secondary)
      } else {
        Picker("Restore point", selection: $restore.chosen) {
          ForEach(model.restorePoints) { Text(restorePointTitle($0)).tag(Optional($0.folder)) }
        }
      }
      HStack {
        Button("Stock firmware from a file…") {
          restore.shown = false
          // After the sheet has gone, so the file panel isn't stacked on it.
          DispatchQueue.main.async { chooseStockFirmware(model) }
        }.help("Put Teenage Engineering’s firmware back from a .uf2 file you downloaded")
        Spacer()
        Button("Cancel") { restore.shown = false }.keyboardShortcut(.cancelAction)
        Button("Restore") {
          if let backup = model.restorePoints.first(where: { $0.folder == restore.chosen }) {
            model.restoreMicFirmware(backup)
          }
          restore.shown = false
        }.keyboardShortcut(.defaultAction)
          .disabled(restore.chosen == nil || !model.micConnected)
      }
    }.padding(20).frame(width: 440)
  }
}

/// What Settings → Mic says about the mic's firmware and its update, or nil.
func micFirmwareNote(
  state: FirmwareUpdate.State, connected: Bool, available: Bool, bundled: String?,
  restoring: Bool = false
) -> String? {
  switch state {
  case .updating: return restoring ? "Restoring the firmware…" : "Updating the firmware…"
  case .squeeze: return "Fully squeeze the handle to switch the mic on."
  case .failed(let reason): return (restoring ? "The restore failed. " : "The update failed. ") + reason
  case .idle:
    guard available, let bundled else { return nil }
    return connected
      ? "Tinktone has firmware \(bundled) for the mic."
      : "Plug in the mic’s USB cable to update its firmware to \(bundled)."
  }
}

/// A restore point as the Restore sheet names it, such as
/// "Firmware 0.1.1, 17 December 2026 at 14:40".
func restorePointTitle(_ backup: FirmwareBackups.Backup) -> String {
  let firmware = backup.firmware.map { "Firmware " + $0 } ?? "Unknown firmware"
  return firmware + ", "
    + backup.date.formatted(.dateTime.day().month(.wide).year().hour().minute())
}

/// Whether Settings → Mic offers to start a flash: no flash is waiting or running.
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
  case .circuitPython: return "CircuitPython"
  case nil: return read ?? "Not read yet"
  }
}

/// Settings → Mic → Restore → Stock firmware from a file…: picks Teenage Engineering's .uf2.
func chooseStockFirmware(_ model: Controller) {
  let panel = NSOpenPanel()
  panel.title = "Choose Teenage Engineering’s firmware"
  panel.prompt = "Flash"
  panel.message =
    "Pick the .uf2 file from teenage.engineering/downloads/ep-2350. Tinktone then shows how to reach the mic’s boot drive."
  panel.allowedContentTypes = [UTType(filenameExtension: "uf2") ?? .data]
  panel.allowsOtherFileTypes = false
  panel.canChooseDirectories = false
  panel.allowsMultipleSelection = false
  if panel.runModal() == .OK, let url = panel.url { model.flashStockFirmware(from: url) }
}
