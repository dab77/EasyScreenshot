import SwiftUI
import AppKit
import Carbon

struct Shortcut: Codable, Equatable {
  let key: UInt32
  let modifiers: UInt32
  static let standard = Shortcut(key: UInt32(kVK_ANSI_S), modifiers: UInt32(cmdKey | shiftKey))
  static let names: [UInt32: String] = {
    var labels: [UInt32: String] = [:]
    for (i, key) in "ASDFHGZXCV§BQWERYT123465=97-80]OU[IP↩LJ'K;\\,/NM.⇥␣`⌫".enumerated() {
      labels[UInt32(i)] = String(key)
    }
    for (i, key) in [
      122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90,
    ].enumerated() {
      labels[UInt32(key)] = "F\(i+1)"
    }
    for (i, key) in [82, 83, 84, 85, 86, 87, 88, 89, 91, 92].enumerated() {
      labels[UInt32(key)] = "Num \(i)"
    }
    return labels.merging([
      123: "←", 124: "→", 125: "↓", 126: "↑", 115: "Home", 119: "End", 116: "Page Up",
      121: "Page Down", 117: "⌦", 76: "⌤",
    ]) { _, new in new }
  }()
  static let flags: [(NSEvent.ModifierFlags, Int, String)] = [
    (.control, controlKey, "⌃"), (.option, optionKey, "⌥"), (.shift, shiftKey, "⇧"),
    (.command, cmdKey, "⌘"),
  ]
  static func mask(_ flags: NSEvent.ModifierFlags) -> UInt32 {
    Self.flags.reduce(0) { flags.contains($1.0) ? $0 | UInt32($1.1) : $0 }
  }
  var label: String {
    Self.flags.filter { modifiers & UInt32($0.1) != 0 }.map { $0.2 }.joined()
      + (Self.names[key] ?? "?")
  }
  var valid: Bool {
    guard let name = Self.names[key] else { return false }
    return modifiers & UInt32(cmdKey | optionKey | controlKey) != 0
      || (name.hasPrefix("F") && name.count > 1)
  }
}

final class ShortcutBinding {
  private let defaults: UserDefaults
  private(set) var current: Shortcut
  private(set) var ref: EventHotKeyRef?
  private var id: UInt32 = 0
  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    if let data = defaults.data(forKey: "captureShortcut"),
      let saved = try? JSONDecoder().decode(Shortcut.self, from: data), saved.valid
    {
      current = saved
    } else {
      current = .standard
    }
  }
  deinit { if let ref { UnregisterEventHotKey(ref) } }
  // Keep the previous binding active until macOS accepts its replacement.
  func bind(_ next: Shortcut, save: Bool = true) -> Bool {
    guard next.valid else { return false }
    if ref != nil && next == current { return true }
    var candidate: EventHotKeyRef?
    id &+= 1
    let result = RegisterEventHotKey(
      next.key, next.modifiers, EventHotKeyID(signature: 0x5348_4f54, id: id),
      GetApplicationEventTarget(), UInt32(kEventHotKeyExclusive), &candidate)
    guard result == noErr, let candidate else { return false }
    if let ref { UnregisterEventHotKey(ref) }
    ref = candidate
    current = next
    if save { defaults.set(try? JSONEncoder().encode(next), forKey: "captureShortcut") }
    return true
  }
}

final class ShortcutWindow: NSWindow, NSWindowDelegate {
  let record = NSButton(title: "", target: nil, action: nil)
  let info = NSTextField(wrappingLabelWithString: "")
  var recording = false
  init() {
    super.init(
      contentRect: NSRect(x: 0, y: 0, width: 400, height: 418), styleMask: [.titled, .closable],
      backing: .buffered, defer: false)
    title = "Настройки EasyScreenshot"
    isReleasedWhenClosed = false
    delegate = self
    let heading = NSTextField(labelWithString: "Снимок экрана")
    heading.font = .systemFont(ofSize: 16, weight: .semibold)
    heading.frame = NSRect(x: 24, y: 146, width: 170, height: 26)
    record.frame = NSRect(x: 194, y: 138, width: 184, height: 40)
    record.bezelStyle = .rounded
    record.target = self
    record.action = #selector(toggleRecord)
    info.frame = NSRect(x: 24, y: 63, width: 352, height: 63)
    info.font = .systemFont(ofSize: 13)
    let reset = NSButton(
      title: "По умолчанию (⇧⌘S)", target: self, action: #selector(resetShortcut))
    reset.frame = NSRect(x: 16, y: 15, width: 186, height: 34)
    let done = NSButton(title: "Готово", target: self, action: #selector(performClose(_:)))
    done.frame = NSRect(x: 280, y: 15, width: 104, height: 34)
    done.keyEquivalent = "\r"
    for view in [heading, record, info, reset, done] {
      view.frame.origin.y += 210
      contentView?.addSubview(view)
    }
    let updates = NSHostingView(rootView: UpdateSettings())
    updates.frame = NSRect(x: 0, y: 0, width: 400, height: 210)
    contentView?.addSubview(updates)
    center()
  }
  func refresh() {
    recording = false
    record.title = app.binding.current.label
    info.textColor = .secondaryLabelColor
    info.stringValue = "Нажмите на сочетание и введите новое. Оно сработает в любом приложении."
    if app.binding.ref == nil { conflict(app.binding.current) }
  }
  func conflict(_ value: Shortcut) {
    info.textColor = .systemRed
    info.stringValue =
      "Не удалось назначить \(value.label). Сочетание может быть занято. Выберите другое."
  }
  @objc func toggleRecord() {
    if recording {
      refresh()
      return
    }
    recording = true
    record.title = "Нажмите клавиши…"
    info.textColor = .secondaryLabelColor
    info.stringValue =
      "Удерживайте ⌘, ⌥ или ⌃ и нажмите клавишу. Также можно выбрать F1–F20. Esc — отмена."
  }
  func apply(_ value: Shortcut) {
    let success = app.binding.bind(value)
    refresh()
    if success { app.updateShortcut() } else { conflict(value) }
  }
  @objc func resetShortcut() { apply(.standard) }
  func windowDidResignKey(_ notification: Notification) { refresh() }
  override func sendEvent(_ event: NSEvent) {
    guard recording, event.type == .keyDown else {
      super.sendEvent(event)
      return
    }
    if event.isARepeat { return }
    if event.keyCode == 53 {
      refresh()
      return
    }
    let value = Shortcut(key: UInt32(event.keyCode), modifiers: Shortcut.mask(event.modifierFlags))
    guard value.valid else {
      info.textColor = .systemRed
      info.stringValue = "Попробуйте другую клавишу вместе с ⌘, ⌥ или ⌃. Esc — отмена."
      return
    }
    apply(value)
  }
}
