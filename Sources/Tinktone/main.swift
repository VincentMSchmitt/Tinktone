import AppKit
import SwiftUI

/// The tallest a settings pane may grow: what fits on the window's screen below the title bar
/// and toolbar. A taller pane is capped and its form scrolls.
final class PaneLimit: ObservableObject {
  @Published var height = CGFloat.infinity
}

/// Gives a pane the window's width and lets its height follow its content, up to the limit.
struct SettingsPane<Content: View>: View {
  @ObservedObject var limit: PaneLimit
  let content: Content
  var body: some View {
    WholePoints { content.frame(width: 630) }.frame(maxHeight: limit.height)
  }
}

/// Rounds its content's height up to whole points. Text can make a pane a fraction of a point
/// tall, and the window, which sizes to whole points, would then not match it.
struct WholePoints: Layout {
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let size = subviews.first?.sizeThatFits(proposal) ?? .zero
    return CGSize(width: size.width, height: size.height.rounded(.up))
  }
  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
  }
}

/// The settings window's tabs. Each pane reports the height its content needs, and the tab view
/// controller resizes the window to the selected pane, keeping its top edge in place.
final class SettingsTabs: NSTabViewController {
  let limit = PaneLimit()
  /// Called with the label of each tab the user selects.
  var selected: ((String) -> Void)?
  convenience init(model: Controller) {
    self.init()
    tabStyle = .toolbar
    title = "Tinktone Settings"
    add("Mic", MicSymbol.outline.image("Mic"), ButtonPanel(model: model))
    add("Audio", "waveform", Panel(model: model, pane: .audio))
    add("Hardware", "cpu", MicPanel(model: model))
    add("Privacy", "hand.raised", Panel(model: model, pane: .privacy))
    add("General", "gearshape", Panel(model: model, pane: .general))
  }
  /// Keeps the tab shown last, so Settings opens there again.
  static func save(_ tab: String, in defaults: UserDefaults = .standard) {
    defaults.set(tab, forKey: "lastSettingsTab")
  }
  /// The tab to open Settings at. An earlier build saved it under another key and the names tabs
  /// had then: Buttons for Mic, and Mic for Hardware.
  static func savedTab(in defaults: UserDefaults = .standard) -> String {
    if let tab = defaults.string(forKey: "lastSettingsTab") { return tab }
    let before = defaults.string(forKey: "lastSettingsPane") ?? "Audio"
    return ["Buttons": "Mic", "Mic": "Hardware"][before] ?? before
  }
  private func add<Content: View>(_ title: String, _ symbol: String, _ content: Content) {
    add(title, NSImage(systemSymbolName: symbol, accessibilityDescription: title), content)
  }
  private func add<Content: View>(_ title: String, _ image: NSImage?, _ content: Content) {
    let host = NSHostingController(rootView: SettingsPane(limit: limit, content: content))
    host.sizingOptions = .preferredContentSize
    host.title = title
    let pane = NSTabViewItem(viewController: host)
    pane.identifier = title
    pane.label = title
    pane.image = image
    addTabViewItem(pane)
  }
  override func viewWillAppear() {
    super.viewWillAppear()
    fitScreen()
  }
  func fitScreen() {
    guard let window = view.window, let screen = window.screen ?? NSScreen.main else { return }
    let chrome = window.frame.height - window.contentRect(forFrameRect: window.frame).height
    limit.height = screen.visibleFrame.height - chrome
  }
  override func tabView(_ tabView: NSTabView, didSelect item: NSTabViewItem?) {
    super.tabView(tabView, didSelect: item)
    guard let item else { return }
    selected?(item.label)
    viewIfLoaded?.window?.title = item.label
  }
}

final class Delegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
  let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
  var panel: NSWindow!
  var setupWindow: NSWindow?
  var setup: Setup?
  var controller: Controller!
  var timer: Timer?
  let state = NSMenuItem(title: "", action: nil, keyEquivalent: "")
  let activity = NSMenuItem(title: "", action: nil, keyEquivalent: "")
  let toggle = NSMenuItem(title: "Pause", action: #selector(pause), keyEquivalent: "")
  private var shownIcon: StatusIcon?
  var notifier: Notifier!
  /// The notifier becomes the notification center's delegate before launch finishes.
  func applicationWillFinishLaunching(_ notification: Notification) {
    notifier = Notifier()
    notifier.opened = { [weak self] pane in self?.show(pane: pane) }
  }
  func applicationDidFinishLaunching(_ notification: Notification) {
    controller = Controller()
    controller.notifier = notifier
    controller.refreshNotifications()
    controller.settingsInFront = { [weak self] in
      NSApp.isActive && self?.panel?.isKeyWindow == true
    }
    controller.icon = { [weak self] active in self?.updateIcon(active) }
    controller.showSetup = { [weak self] in self?.showSetup() }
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
      withTitle: "Quit Tinktone", action: #selector(NSApplication.terminate(_:)),
      keyEquivalent: "q")
    item.menu = menu
    let panes = SettingsTabs(model: controller)
    let savedTab = SettingsTabs.savedTab()
    panes.selectedTabViewItemIndex = panes.tabViewItems.firstIndex { $0.label == savedTab } ?? 0
    panes.selected = { SettingsTabs.save($0) }
    panel = NSWindow(contentViewController: panes)
    panel.toolbarStyle = .preference
    panel.tabbingMode = .disallowed
    panel.delegate = self
    panel.title = panes.tabViewItems[panes.selectedTabViewItemIndex].label
    panel.styleMask = [.titled, .closable, .miniaturizable]
    panel.isReleasedWhenClosed = false
    panes.fitScreen()
    if let size = panes.tabViewItems[panes.selectedTabViewItemIndex].viewController?
      .preferredContentSize
    {
      panel.setContentSize(size)
    }
    panel.center()
    NotificationCenter.default.addObserver(
      forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
    ) { [weak self] _ in (self?.panel.contentViewController as? SettingsTabs)?.fitScreen() }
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
    if controller.config["onboarding_done"] as? Bool != true {
      showSetup()
    } else if !controller.mic || !controller.access
    {
      show(nil)
    }
  }
  func updateIcon(_ active: Bool) {
    let icon = StatusIcon(enabled: controller.enabled, dictating: active)
    guard shownIcon != icon else { return }
    shownIcon = icon
    let image = icon.image()
    if icon == .paused, let red = image?.withSymbolConfiguration(.init(paletteColors: [.systemRed])) {
      red.isTemplate = false
      item.button?.image = red
    } else {
      item.button?.image = image
    }
  }
  func windowDidResignKey(_ notification: Notification) { controller.cancelRecording() }
  func windowWillClose(_ notification: Notification) {
    guard notification.object as? NSWindow === setupWindow else { return }
    setup?.close()
    setup = nil
    setupWindow = nil
  }
  /// Opens the setup guide at its first step, or brings an open one to the front.
  func showSetup() {
    if setupWindow?.isVisible != true {
      setup?.close()
      let guide = Setup(model: controller)
      let window = NSWindow(
        contentViewController: NSHostingController(
          rootView: SetupView(setup: guide, model: controller)))
      window.styleMask = [.titled, .closable]
      window.title = "Tinktone Setup"
      window.tabbingMode = .disallowed
      window.isReleasedWhenClosed = false
      window.delegate = self
      window.center()
      guide.finished = { [weak window] in window?.close() }
      setup = guide
      setupWindow = window
    }
    setupWindow?.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }
  func windowDidChangeScreen(_ notification: Notification) {
    (panel.contentViewController as? SettingsTabs)?.fitScreen()
  }
  /// A taller tab grows the window downwards; move it up if its bottom left the screen.
  func windowDidResize(_ notification: Notification) {
    guard let floor = panel.screen?.visibleFrame.minY, panel.frame.minY < floor else { return }
    panel.setFrameOrigin(NSPoint(x: panel.frame.minX, y: floor))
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
  /// Opens Settings at the tab labelled `pane`, such as "Hardware".
  func show(pane: String) {
    let tabs = panel.contentViewController as? SettingsTabs
    if let index = tabs?.tabViewItems.firstIndex(where: { $0.label == pane }) {
      tabs?.selectedTabViewItemIndex = index
    }
    show(nil)
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
let app = NSApplication.shared
let delegate = Delegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
