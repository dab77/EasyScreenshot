import AppKit
import Carbon
import ScreenCaptureKit

let application = NSApplication.shared
#if SWIFT_PACKAGE
  let assets = Bundle.module
#else
  let assets = Bundle.main
#endif
func tr(_ key: String) -> String { NSLocalizedString(key, bundle: assets, comment: "") }
func icon(_ name: String) -> NSImage {
  assets.image(forResource: name) ?? NSImage(
    systemSymbolName: "camera", accessibilityDescription: nil)!
}
func warn(_ message: String) {
  NSApp.activate(ignoringOtherApps: true)
  let a = NSAlert()
  a.messageText = message
  a.window.level = .statusBar + 1
  a.runModal()
}
let app = EasyScreenshot()
#if SELF_TEST
  if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--test" {
    application.setActivationPolicy(.accessory)
    Task { @MainActor in
      do {
        try await selfTest()
        exit(0)
      } catch {
        print(error)
        exit(1)
      }
    }
    application.run()
  }
#endif
class EasyScreenshot: NSObject, NSApplicationDelegate {
  lazy var status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
  lazy var launcher: NSWindow = {
    let w = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 280, height: 142),
      styleMask: [.titled, .closable], backing: .buffered, defer: false)
    w.title = "EasyScreenshot"
    w.isReleasedWhenClosed = false
    let button = NSButton(
      title: " Screenshot", image: brandIcon(64), target: self, action: #selector(capture))
    button.frame = NSRect(x: 20, y: 48, width: 240, height: 76)
    button.bezelStyle = .regularSquare
    button.imageScaling = .scaleProportionallyDown
    button.font = .systemFont(ofSize: 17, weight: .medium)
    button.keyEquivalent = "\r"
    w.contentView?.addSubview(button)
    hint.frame = NSRect(x: 12, y: 14, width: 150, height: 22)
    hint.alignment = .center
    hint.textColor = .secondaryLabelColor
    w.contentView?.addSubview(hint)
    let settings = NSButton(title: "Настройки…", target: self, action: #selector(showSettings))
    settings.frame = NSRect(x: 150, y: 8, width: 120, height: 34)
    w.contentView?.addSubview(settings)
    w.center()
    return w
  }()
  func showLauncher() {
    NSApp.activate(ignoringOtherApps: true)
    launcher.makeKeyAndOrderFront(nil)
  }
  var overlays = [NSWindow]()
  let binding = ShortcutBinding()
  let hint = NSTextField(labelWithString: "")
  lazy var settings = ShortcutWindow()
  @objc func showSettings() {
    settings.refresh()
    NSApp.activate(ignoringOtherApps: true)
    settings.makeKeyAndOrderFront(nil)
  }
  func updateShortcut() {
    let label = binding.current.label
    hint.stringValue = binding.ref == nil ? label + " занято" : label
    menu.items.first?.title = "Screenshot     " + hint.stringValue
    status.button?.toolTip = "Screenshot  " + hint.stringValue
  }
  let menu = NSMenu()
  var busy = false
  private var ready = false
  func applicationDidFinishLaunching(_ n: Notification) {
    Task { @MainActor in
      if await Installation.offer() {
        NSApp.terminate(nil)
        return
      }
      start()
    }
  }
  private func start() {
    ready = true
    status.isVisible = true
    status.button?.image = menuIcon()
    status.button?.target = self
    status.button?.action = #selector(toggle)
    status.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
    let item = menu.addItem(withTitle: "Screenshot", action: #selector(capture), keyEquivalent: "")
    item.target = self
    item.image = brandIcon(22)
    menu.addItem(.separator())
    menu.addItem(withTitle: "Настройки…", action: #selector(showSettings), keyEquivalent: ",")
      .target = self
    menu.addItem(
      withTitle: tr("Quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"
    ).target = NSApp
    var type = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(
      GetApplicationEventTarget(),
      { _, event, _ in
        DispatchQueue.main.async {
          if app.settings.recording { app.settings.refresh() } else { app.capture() }
        }
        return noErr
      }, 1, &type, nil, nil)
    _ = binding.bind(binding.current, save: false)
    updateShortcut()
    showLauncher()
  }
  @objc func toggle() {
    if let button = status.button, NSApp.currentEvent?.type == .rightMouseUp {
      menu.popUp(positioning: nil, at: .zero, in: button)
    } else {
      capture()
    }
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    if ready && overlays.isEmpty { showLauncher() }
    return true
  }
  func dismiss() {
    overlays.forEach { $0.orderOut(nil) }
    overlays = []
  }
  @objc func capture() {
    guard !busy else { return }
    busy = true
    launcher.orderOut(nil)
    settings.orderOut(nil)
    dismiss()
    Task { @MainActor in
      defer { busy = false }
      do {
        try await Task.sleep(for: .milliseconds(200))
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
          let alert = NSAlert()
          alert.messageText = tr("Please allow permissions for EasyScreenshot and reload it.")
          alert.informativeText = "EasyScreenshot"
          alert.addButton(withTitle: tr("Open System Preferences"))
          alert.addButton(withTitle: tr("Cancel"))
          NSApp.activate(ignoringOtherApps: true)
          if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(
              URL(
                string:
                  "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
          }
          return
        }
        let content = try await SCShareableContent.excludingDesktopWindows(
          false, onScreenWindowsOnly: true)
        var shots = [(NSScreen, CGImage)]()
        for screen in NSScreen.screens {
          guard
            let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32,
            let display = content.displays.first(where: { $0.displayID == id })
          else { continue }
          let filter = SCContentFilter(display: display, excludingWindows: [])
          let config = SCStreamConfiguration()
          config.width = Int(screen.frame.width * screen.backingScaleFactor)
          config.height = Int(screen.frame.height * screen.backingScaleFactor)
          config.showsCursor = false
          let cg = try await SCScreenshotManager.captureImage(
            contentFilter: filter, configuration: config)
          shots.append((screen, cg))
        }
        if shots.isEmpty {
          warn(tr("Couldn’t capture the screen."))
          return
        }
        NSApp.activate(ignoringOtherApps: true)
        for (screen, cg) in shots {
          let w = Overlay(
            contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
          w.level = .statusBar + 1
          w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
          w.acceptsMouseMovedEvents = true
          let canvas = Canvas(frame: NSRect(origin: .zero, size: screen.frame.size))
          canvas.source = cg
          w.contentView = canvas
          overlays.append(w)
          w.makeKeyAndOrderFront(nil)
          w.makeFirstResponder(canvas)
        }
        overlays.first(where: { $0.frame.contains(NSEvent.mouseLocation) })?.makeKey()
      } catch { warn(error.localizedDescription) }
    }
  }
}
#if SELF_TEST
  if CommandLine.arguments.contains("--check-shortcuts") {
    checkShortcuts()
    exit(0)
  }
#endif
application.delegate = app
application.setActivationPolicy(.accessory)
application.run()
