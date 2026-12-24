#if SELF_TEST
  import AppKit
  import Carbon

  func checkInstallation() throws {
    let fm = FileManager.default
    let home = fm.homeDirectoryForCurrentUser
    precondition(!Installation.shouldOffer(Installation.destination))
    precondition(
      !Installation.shouldOffer(
        home.appendingPathComponent("Applications/Tools/EasyScreenshot.app")))
    precondition(
      !Installation.shouldOffer(URL(fileURLWithPath: "/Applications/Tools/EasyScreenshot.app")))
    precondition(
      Installation.shouldOffer(URL(fileURLWithPath: "/Applications-old/EasyScreenshot.app")))
    precondition(!Installation.shouldOffer(URL(fileURLWithPath: "/tmp/EasyScreenshot")))
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    let source = root.appendingPathComponent("Source.app")
    let target = root.appendingPathComponent("Target.app")
    let moved = root.appendingPathComponent("Moved.app")
    try fm.createDirectory(at: source, withIntermediateDirectories: false)
    let marker = source.appendingPathComponent("marker")
    try Data("test".utf8).write(to: marker)
    try Installation.install(from: source, to: target, replacing: false, copyOnly: true)
    precondition(fm.fileExists(atPath: marker.path))
    for replace in [false, true] {
      do {
        try Installation.install(from: source, to: target, replacing: replace, copyOnly: false)
        preconditionFailure("Unexpected overwrite")
      } catch {
        precondition(fm.fileExists(atPath: marker.path) && fm.fileExists(atPath: target.path))
      }
    }
    try Installation.install(from: source, to: moved, replacing: false, copyOnly: false)
    precondition(
      !fm.fileExists(atPath: source.path)
        && fm.fileExists(atPath: moved.appendingPathComponent("marker").path))
    print("Installation paths, move, copy and overwrite protection OK")
  }

  @MainActor func selfTest() async throws {
    try checkInstallation()
    let ctx = CGContext(
      data: nil, width: 1600, height: 1000, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(NSColor.blue.cgColor)
    ctx.fill(CGRect(x: 0, y: 0, width: 1600, height: 1000))
    ctx.setFillColor(NSColor.red.cgColor)
    ctx.fill(CGRect(x: 200, y: 200, width: 100, height: 100))
    let canvas = Canvas(frame: NSRect(x: 0, y: 0, width: 800, height: 500))
    canvas.source = ctx.makeImage()
    canvas.area = CGRect(x: 100, y: 100, width: 600, height: 350)
    let crop = canvas.result()!
    precondition(crop.pixelsWide == 1200 && crop.pixelsHigh == 700)
    precondition(crop.colorAt(x: 5, y: 695)!.redComponent > 0.9)
    precondition(crop.colorAt(x: 5, y: 5)!.blueComponent > 0.9)
    canvas.marks = [
      Mark(
        tool: 1, points: [CGPoint(x: 150, y: 150), CGPoint(x: 300, y: 300)], color: .green, width: 4
      )
    ]
    let edited = canvas.result()!
    precondition(edited.colorAt(x: 100, y: 500)!.greenComponent > 0.9)
    canvas.marks.append(
      Mark(
        tool: 6, points: [CGPoint(x: 120, y: 120), CGPoint(x: 200, y: 200)], color: .red, width: 3))
    _ = canvas.result()
    let cached = canvas.marks[1].mosaic!.image
    _ = canvas.result()
    precondition(canvas.marks[1].mosaic?.image === cached)
    canvas.marks[1].points[1].x += 40
    _ = canvas.result()
    precondition(canvas.marks[1].mosaic?.image !== cached)
    canvas.undoMark()
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    precondition(ClipboardPNG.publish(edited, to: board))
    for type in [NSPasteboard.PasteboardType.tiff, .png] {
      let data = board.data(forType: type)!
      precondition(NSBitmapImageRep(data: data)?.pixelsWide == 1200)
    }
    print("Private clipboard TIFF and PNG OK")

    canvas.toolbar()
    let bar = canvas.bar!
    canvas.toolbar()
    precondition(canvas.bar === bar)
    let buttons = bar.subviews.compactMap { $0 as? NSButton }.filter {
      $0.imagePosition == .imageOnly
    }
    precondition(buttons.count == 11 && buttons.allSatisfy { ($0.image?.size.width ?? 0) >= 18 })
    let bitmap = bar.bitmapImageRepForCachingDisplay(in: bar.bounds)!
    bar.cacheDisplay(in: bar.bounds, to: bitmap)
    try bitmap.representation(using: .png, properties: [:])!.write(
      to: URL(fileURLWithPath: CommandLine.arguments[2]))
    let window = Overlay(
      contentRect: canvas.bounds, styleMask: .borderless, backing: .buffered, defer: false)
    window.contentView = canvas
    canvas.action(buttons.first { $0.tag == 7 }!)
    let field = canvas.textField!
    precondition(
      field.superview === canvas && !field.isHidden && canvas.bounds.contains(field.frame))
    let editor = field.currentEditor() as! NSTextView
    precondition(window.firstResponder === editor)
    editor.string = "Проверка"
    canvas.beginText(at: CGPoint(x: 699, y: 449))
    precondition(canvas.bounds.contains(field.frame))
    editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    precondition(canvas.textField == nil && canvas.marks.last?.text == "Проверка")
    precondition(canvas.area.contains(canvas.marks.last!.points[0]))
    precondition(canvas.result() != nil && window.firstResponder === canvas)
    canvas.beginText(at: CGPoint(x: 200, y: 200))
    let second = canvas.textField!.currentEditor() as! NSTextView
    second.string = "Отмена"
    second.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
    precondition(canvas.textField == nil && canvas.marks.count == 2)
    print("Text input, focus, Return and Escape OK")
    try await checkSave(canvas, window)
  }

  @MainActor func checkSave(_ canvas: Canvas, _ window: Overlay) async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: dir) }
    for ext in ["png", "jpg", "pdf"] {
      let file = dir.appendingPathComponent("Тест снимка." + ext)
      try await canvas.writeScreenshot(to: file)
      let data = try Data(contentsOf: file)
      if ext == "pdf" {
        precondition(NSPDFImageRep(data: data)?.pageCount == 1)
      } else {
        precondition(NSBitmapImageRep(data: data)?.pixelsWide == 1200)
      }
    }
    print("PNG/JPEG/PDF file round trip OK")
    func waitFor(_ condition: () -> Bool) async -> Bool {
      let deadline = Date().addingTimeInterval(5)
      while !condition() && Date() < deadline {
        try? await Task.sleep(for: .milliseconds(50))
      }
      return condition()
    }
    NSApp.activate(ignoringOtherApps: true)
    app.overlays = [window]
    window.level = .statusBar + 1
    window.makeKeyAndOrderFront(nil)
    let button = canvas.bar!.subviews.compactMap { $0 as? NSButton }.first { $0.tag == 11 }!
    try? await Task.sleep(for: .milliseconds(250))
    canvas.action(button)
    guard let panel = canvas.savePanel else { throw CocoaError(.fileWriteUnknown) }
    guard await waitFor({ panel.isVisible && panel.isKeyWindow && !window.isVisible }) else {
      print(
        "Panel visibility", panel.isVisible, "key", panel.isKeyWindow, "overlay", window.isVisible)
      panel.cancel(nil)
      throw CocoaError(.fileWriteUnknown)
    }
    let formats = panel.accessoryView as! NSPopUpButton
    formats.selectItem(at: 2)
    canvas.formatChanged(formats)
    precondition(panel.nameFieldStringValue.hasSuffix(".pdf"))
    panel.cancel(nil)
    let restored = await waitFor { window.isVisible && !app.busy && canvas.savePanel == nil }
    precondition(restored)
    precondition(canvas.marks.count == 2 && !canvas.area.isEmpty)
    app.dismiss()
    print("Save dialog visibility, focus, format and cancellation OK")
  }

  func checkShortcuts() {
    let suite = "EasyScreenshot.tests." + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let sample = Shortcut(
      key: UInt32(kVK_ANSI_K), modifiers: Shortcut.mask([.control, .option, .shift]))
    let other = Shortcut(
      key: UInt32(kVK_ANSI_L), modifiers: Shortcut.mask([.control, .option, .shift]))
    precondition(sample.label == "⌃⌥⇧K" && other.label == "⌃⌥⇧L")
    let binding = ShortcutBinding(defaults: defaults)
    precondition(binding.current == .standard)
    precondition(!binding.bind(Shortcut(key: 1, modifiers: 0)))
    precondition(binding.bind(sample))
    precondition(ShortcutBinding(defaults: defaults).current == sample)
    precondition(binding.bind(other))
    precondition(ShortcutBinding(defaults: defaults).current == other)
    let occupied = Shortcut(key: UInt32(kVK_ANSI_S), modifiers: UInt32(cmdKey | shiftKey))
    if !binding.bind(occupied) {
      precondition(binding.current == other && binding.ref != nil)
      print("Conflict handled")
    }
    app.settings.refresh()
    app.settings.toggleRecord()
    precondition(app.settings.recording)
    app.settings.refresh()
    precondition(!app.settings.recording)
    print("Shortcut tests passed")
  }
#endif
