#if SELF_TEST
  import AppKit
  import Carbon

  func selfTest() throws {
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
    for format in [NSBitmapImageRep.FileType.png, .jpeg] {
      let data = edited.representation(using: format, properties: [:])!
      precondition(NSBitmapImageRep(data: data)?.pixelsWide == 1200)
    }
    let pdf = canvas.pdf(edited)
    precondition(NSPDFImageRep(data: pdf)?.pageCount == 1)

    canvas.toolbar()
    let bar = canvas.bar!
    let buttons = bar.subviews.compactMap { $0 as? NSButton }.filter {
      $0.imagePosition == .imageOnly
    }
    precondition(buttons.count == 11 && buttons.allSatisfy { ($0.image?.size.width ?? 0) >= 18 })
    let bitmap = bar.bitmapImageRepForCachingDisplay(in: bar.bounds)!
    bar.cacheDisplay(in: bar.bounds, to: bitmap)
    try bitmap.representation(using: .png, properties: [:])!.write(
      to: URL(fileURLWithPath: CommandLine.arguments[2]))
    print("OK")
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
