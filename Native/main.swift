import AppKit
import SwiftUI

final class SettingsTabs: NSTabViewController {
  override func tabView(_ tabView: NSTabView, didSelect item: NSTabViewItem?) {
    super.tabView(tabView, didSelect: item)
    guard let window = viewIfLoaded?.window, let item else { return }
    window.title = "TINK Agent — " + item.label
    let height: CGFloat = item.label == "Buttons" ? 370 : 548
    window.setContentSize(NSSize(width: 630, height: height))
  }
}

final class Delegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
  let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
  var panel: NSWindow!
  var controller: Controller!
  var timer: Timer?
  let state = NSMenuItem(title: "", action: nil, keyEquivalent: "")
  let activity = NSMenuItem(title: "", action: nil, keyEquivalent: "")
  let toggle = NSMenuItem(title: "Pause", action: #selector(pause), keyEquivalent: "")
  var symbol = ""
  func applicationDidFinishLaunching(_ notification: Notification) {
    controller = Controller()
    controller.icon = { [weak self] active in self?.updateIcon(active) }
    updateIcon(false)
    let menu = NSMenu()
    menu.delegate = self
    menu.addItem(state)
    menu.addItem(activity)
    menu.addItem(.separator())
    toggle.target = self
    menu.addItem(toggle)
    menu.addItem(.separator())
    menu.addItem(withTitle: "Settings…", action: #selector(show(_:)), keyEquivalent: ",").target =
      self
    menu.addItem(.separator())
    menu.addItem(
      withTitle: "Quit TINK Agent", action: #selector(NSApplication.terminate(_:)),
      keyEquivalent: "q")
    item.menu = menu
    let panes = SettingsTabs()
    panes.tabStyle = .toolbar
    panes.title = "TINK Agent Settings"
    func addPane<Content: View>(_ title: String, _ symbol: String, _ content: Content) {
      let host = NSHostingController(rootView: content)
      host.sizingOptions = []
      host.title = title
      let pane = NSTabViewItem(viewController: host)
      pane.identifier = title
      pane.label = title
      pane.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
      panes.addTabViewItem(pane)
    }
    addPane("Buttons", "keyboard", ButtonPanel(model: controller))
    addPane("Audio", "waveform", Panel(model: controller, pane: .audio))
    addPane("Privacy", "hand.raised", Panel(model: controller, pane: .privacy))
    addPane("General", "gearshape", Panel(model: controller, pane: .general))
    let savedPane = UserDefaults.standard.string(forKey: "lastSettingsPane") ?? "Audio"
    panes.selectedTabViewItemIndex = panes.tabViewItems.firstIndex { $0.label == savedPane } ?? 0
    panel = NSWindow(contentViewController: panes)
    panel.toolbarStyle = .preference
    panel.tabbingMode = .disallowed
    panel.delegate = self
    panel.title = "TINK Agent — Audio"
    panel.styleMask = [.titled, .closable, .miniaturizable]
    panel.isReleasedWhenClosed = false
    panel.contentMinSize = NSSize(width: 630, height: 300)
    panel.contentMaxSize = NSSize(width: 630, height: 2000)
    let initialHeight: CGFloat =
      panes.tabViewItems[panes.selectedTabViewItemIndex].label == "Buttons" ? 370 : 548
    panel.setContentSize(NSSize(width: 630, height: initialHeight))
    panel.center()
    let mainMenu = NSMenu()
    let appMenu = NSMenu()
    mainMenu.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = appMenu
    appMenu.addItem(
      withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    let edit = NSMenu(title: "Edit")
    mainMenu.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = edit
    for (name, key) in [("Cut", "x"), ("Copy", "c"), ("Paste", "v"), ("Select All", "a")] {
      let selector = name == "Select All" ? "selectAll:" : name.lowercased() + ":"
      edit.addItem(withTitle: name, action: NSSelectorFromString(selector), keyEquivalent: key)
    }
    NSApp.mainMenu = mainMenu
    tick()
    timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.tick()
    }
    if (controller.backend == "apple" && !controller.speech)
      || controller.config["onboarding_done"] as? Bool != true || !controller.mic
      || !controller.access
    {
      show(nil)
    }
  }
  func updateIcon(_ active: Bool) {
    let paused = !controller.enabled
    let name = paused ? "mic.slash.fill" : (active ? "waveform" : "mic.fill")
    guard symbol != name else { return }
    symbol = name
    let image = NSImage(
      systemSymbolName: name, accessibilityDescription: paused ? "Listening paused" : "TINK Agent")
    if paused, let red = image?.withSymbolConfiguration(.init(paletteColors: [.systemRed])) {
      red.isTemplate = false
      item.button?.image = red
    } else {
      item.button?.image = image
    }
  }
  func windowDidResignKey(_ notification: Notification) { controller.cancelRecording() }
  func tabView(_ tabView: NSTabView, didSelect item: NSTabViewItem?) {
    guard let item else { return }
    panel.title = "TINK Agent — " + item.label
    UserDefaults.standard.set(item.label, forKey: "lastSettingsPane")
  }
  func menuNeedsUpdate(_ menu: NSMenu) { tick() }
  func tick() {
    controller.refresh()
    let status = controller.status
    let label = NSMutableAttributedString(
      string: "●  ",
      attributes: [.foregroundColor: status.color, .font: NSFont.systemFont(ofSize: 11)])
    label.append(
      NSAttributedString(
        string: status.rawValue + " · " + controller.device,
        attributes: [.foregroundColor: NSColor.labelColor, .font: NSFont.menuFont(ofSize: 0)]))
    state.attributedTitle = label
    activity.attributedTitle = NSAttributedString(
      string: String(controller.last.prefix(65)),
      attributes: [
        .foregroundColor: NSColor.secondaryLabelColor,
        .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
      ])
    activity.toolTip = controller.last
    toggle.title = controller.enabled ? "Pause Listening" : "Resume Listening"
  }
  @objc func pause() {
    controller.set("enabled", !controller.enabled)
    tick()
  }
  @objc func show(_ sender: NSMenuItem?) {
    controller.cancelRecording()
    if panel.isMiniaturized { panel.deminiaturize(nil) }
    panel.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
let app = NSApplication.shared
let delegate = Delegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
