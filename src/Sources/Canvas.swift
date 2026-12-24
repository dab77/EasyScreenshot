import AppKit
import Carbon.HIToolbox
import UniformTypeIdentifiers

final class Overlay: NSWindow {
  override var canBecomeKey: Bool { true }
  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if event.keyCode == kVK_ANSI_S,
      event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command,
      let canvas = contentView as? Canvas
    {
      canvas.save()
      return true
    }
    return super.performKeyEquivalent(with: event)
  }
}
func box(_ a: CGPoint, _ b: CGPoint) -> CGRect {
  CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
}

struct Mark {
  var tool: Int
  var points: [CGPoint]
  var color: NSColor
  var width: CGFloat
  var text = ""
  var picture: NSImage?
  var mosaic: (rect: CGRect, image: NSImage)?
  mutating func paint(_ source: NSImage) {
    let a = points.first!
    let b = points.last!
    let rect = box(a, b)
    color.set()
    let p = NSBezierPath()
    p.lineWidth = width
    p.lineCapStyle = .round
    p.lineJoinStyle = .round
    switch tool {
    case 1: p.appendRect(rect)
    case 2: p.appendOval(in: rect)
    case 3, 4:
      p.move(to: a)
      p.line(to: b)
      if tool == 4 {
        let angle = atan2(a.y - b.y, a.x - b.x)
        for offset in [-0.48, 0.48] {
          p.move(to: b)
          p.line(
            to: CGPoint(
              x: b.x + cos(angle + offset) * width * 5, y: b.y + sin(angle + offset) * width * 5))
        }
      }
    case 5:
      p.move(to: a)
      for q in points { p.line(to: q) }
      if points.count == 1 { p.line(to: a) }
    case 6:
      guard rect.width >= 1, rect.height >= 1 else { return }
      if mosaic?.rect != rect {
        let small = NSImage(
          size: NSSize(
            width: max(1, floor(rect.width / 12)), height: max(1, floor(rect.height / 12)))
        )
        small.lockFocus()
        source.draw(
          in: NSRect(origin: .zero, size: small.size), from: rect, operation: .copy, fraction: 1)
        small.unlockFocus()
        mosaic = (rect, small)
      }
      NSGraphicsContext.saveGraphicsState()
      NSGraphicsContext.current?.imageInterpolation = .none
      mosaic?.image.draw(in: rect)
      NSGraphicsContext.restoreGraphicsState()
    case 7:
      (text as NSString).draw(
        at: a,
        withAttributes: [
          .font: NSFont.boldSystemFont(ofSize: 14 + width * 3), .foregroundColor: color,
        ])
    case 8: picture?.draw(in: rect)
    default: break
    }
    p.stroke()
  }
}

final class Canvas: NSView, NSTextFieldDelegate {
  var source: CGImage!
  lazy var photo = NSImage(cgImage: source, size: bounds.size)
  var area = CGRect.zero
  var start = CGPoint.zero
  var original = CGRect.zero
  var moving = false
  var drawing = false
  var tool = 0
  var marks = [Mark]()
  var color = NSColor.systemRed
  var width: CGFloat = 3
  var picture: NSImage?
  private lazy var toolPanel = makeToolbar()
  var bar: NSView?
  private(set) var textField: NSTextField?
  private var textOrigin = CGPoint.zero

  func beginText(at point: CGPoint) {
    guard !area.isEmpty else { return }
    let field = textField ?? NSTextField()
    let h: CGFloat = 34
    let w = min(320, bounds.width - 16)
    textOrigin = point
    let x = max(8, min(point.x - 6, bounds.width - w - 8))
    var y = max(8, min(point.y - 5, bounds.height - h - 8))
    if let frame = bar?.frame, frame.intersects(CGRect(x: x, y: y, width: w, height: h)) {
      y = frame.maxY + h + 8 < bounds.height ? frame.maxY + 6 : frame.minY - h - 6
    }
    field.frame = CGRect(x: x, y: y, width: w, height: h)
    field.appearance = NSAppearance(named: .aqua)
    field.font = .systemFont(ofSize: 18)
    field.placeholderString = tr("Add text")
    field.bezelStyle = .roundedBezel
    field.usesSingleLineMode = true
    field.focusRingType = .exterior
    field.delegate = self
    if textField == nil {
      textField = field
      addSubview(field, positioned: .above, relativeTo: nil)
    }
    window?.makeFirstResponder(field)
    window?.invalidateCursorRects(for: self)
  }

  func endText(commit: Bool) {
    guard let field = textField else { return }
    let value = field.currentEditor()?.string ?? field.stringValue
    textField = nil
    field.delegate = nil
    field.abortEditing()
    field.removeFromSuperview()
    if commit && !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      let size = (value as NSString).size(withAttributes: [
        .font: NSFont.boldSystemFont(ofSize: 14 + width * 3)
      ])
      let origin = CGPoint(
        x: max(area.minX, min(textOrigin.x, area.maxX - size.width)),
        y: max(area.minY, min(textOrigin.y, area.maxY - size.height)))
      marks.append(Mark(tool: 7, points: [origin], color: color, width: width, text: value))
      needsDisplay = true
    }
    window?.makeFirstResponder(self)
    window?.invalidateCursorRects(for: self)
  }

  func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
    switch selector {
    case #selector(NSResponder.insertNewline(_:)): endText(commit: true)
    case #selector(NSResponder.cancelOperation(_:)): endText(commit: false)
    default: return false
    }
    return true
  }

  var scale: CGFloat { CGFloat(source.width) / bounds.width }
  override var acceptsFirstResponder: Bool { true }
  override func resetCursorRects() {
    addCursorRect(bounds, cursor: .crosshair)
    if let bar { addCursorRect(bar.frame, cursor: .arrow) }
    if let textField { addCursorRect(textField.frame, cursor: .iBeam) }
  }
  func paint() {
    photo.draw(in: bounds)
    for i in marks.indices { marks[i].paint(photo) }
  }
  override func draw(_ dirtyRect: NSRect) {
    paint()
    let shade = NSBezierPath(rect: bounds)
    shade.appendRect(area)
    shade.windingRule = .evenOdd
    NSColor.black.withAlphaComponent(0.44).setFill()
    shade.fill()
    guard !area.isEmpty else { return }
    NSColor.white.setStroke()
    NSBezierPath(rect: area).stroke()
    for x in [area.minX, area.maxX] {
      for y in [area.minY, area.maxY] {
        NSColor.white.setFill()
        NSBezierPath(ovalIn: CGRect(x: x - 4, y: y - 4, width: 8, height: 8)).fill()
      }
    }
    let label = "\(Int(area.width*scale)) × \(Int(area.height*scale))"
    (label as NSString).draw(
      at: CGPoint(x: min(area.minX, bounds.width - 112), y: min(area.maxY + 5, bounds.height - 22)),
      withAttributes: [
        .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium),
        .foregroundColor: NSColor.white, .backgroundColor: NSColor.black.withAlphaComponent(0.7),
      ])
  }
  func point(_ event: NSEvent) -> CGPoint {
    let p = convert(event.locationInWindow, from: nil)
    return CGPoint(
      x: min(bounds.width, max(0, p.x.rounded())), y: min(bounds.height, max(0, p.y.rounded())))
  }
  override func mouseDown(with e: NSEvent) {
    window?.makeKeyAndOrderFront(nil)
    if textField != nil {
      if area.contains(point(e)) { beginText(at: point(e)) }
      return
    }
    window?.makeFirstResponder(self)
    app.overlays.removeAll { overlay in
      guard overlay !== window else { return false }
      overlay.orderOut(nil)
      return true
    }
    start = point(e)
    original = area
    moving = false
    drawing = false
    if area.contains(start) && e.clickCount == 2 && tool == 0 {
      copyShot()
      return
    }
    if area.contains(start) && tool > 0 {
      if tool == 7 {
        beginText(at: start)
        return
      }
      var mark = Mark(tool: tool, points: [start], color: color, width: width)
      if tool == 8 { mark.picture = picture }
      marks.append(mark)
      drawing = true
    } else if !area.isEmpty && [area.minX, area.maxX].contains(where: { abs($0 - start.x) < 9 })
      && [area.minY, area.maxY].contains(where: { abs($0 - start.y) < 9 })
    {
      start = CGPoint(
        x: start.x < area.midX ? area.maxX : area.minX,
        y: start.y < area.midY ? area.maxY : area.minY)
    } else if area.contains(start) {
      moving = true
    } else {
      area = .zero
      marks = []
      picture = nil
      tool = 0
    }
    bar?.removeFromSuperview()
    bar = nil
    needsDisplay = true
  }
  override func mouseDragged(with e: NSEvent) {
    guard textField == nil else { return }
    let previous = area
    var q = point(e)
    if drawing, !marks.isEmpty {
      q.x = max(area.minX, min(q.x, area.maxX))
      q.y = max(area.minY, min(q.y, area.maxY))
      let i = marks.count - 1
      let last = marks[i].points.last!
      guard last != q else { return }
      let damage = tool == 5 ? box(last, q) : box(start, last).union(box(start, q))
      let margin = marks[i].width * (tool == 4 ? 6 : 1) + 2
      setNeedsDisplay(damage.insetBy(dx: -margin, dy: -margin))
      if tool == 5 || marks[i].points.count == 1 {
        marks[i].points.append(q)
      } else {
        marks[i].points[1] = q
      }
    } else if moving {
      area.origin.x = max(0, min(bounds.width - area.width, original.minX + q.x - start.x))
      area.origin.y = max(0, min(bounds.height - area.height, original.minY + q.y - start.y))
    } else {
      area = box(start, q)
    }
    if area != previous {
      // Include handles and the dimensions label, even near the display edge.
      for rect in [previous, area] where !rect.isEmpty {
        setNeedsDisplay(rect.insetBy(dx: -6, dy: -6))
        setNeedsDisplay(
          CGRect(
            x: min(rect.minX, bounds.width - 112) - 2,
            y: min(rect.maxY + 5, bounds.height - 22) - 2, width: 150, height: 26))
      }
    }
  }
  override func mouseUp(with e: NSEvent) {
    drawing = false
    moving = false
    if !area.isEmpty && textField == nil { toolbar() }
  }
  override func rightMouseDown(with e: NSEvent) { app.dismiss() }
  override func keyDown(with e: NSEvent) {
    if e.keyCode == 53 {
      app.dismiss()
      return
    }
    if e.modifierFlags.contains(.command) {
      switch e.charactersIgnoringModifiers {
      case "a":
        area = bounds
        toolbar()
        needsDisplay = true
      case "c": copyShot()
      case "s": save()
      case "z": undoMark()
      default: break
      }
    } else if e.keyCode == 36 {
      copyShot()
    }
  }
  func undoMark() {
    if !marks.isEmpty {
      marks.removeLast()
      needsDisplay = true
    }
  }
  func toolbar() {
    let panel = toolPanel
    panel.setFrameOrigin(
      CGPoint(
        x: max(0, min(bounds.width - 552, area.maxX - 552)),
        y: area.minY >= 58 ? area.minY - 56 : min(bounds.height - 52, area.maxY + 8)))
    for case let button as NSButton in panel.subviews {
      if button.tag == 9 { button.contentTintColor = color }
      if (1...8).contains(button.tag) {
        button.layer?.backgroundColor =
          button.tag == tool ? NSColor.white.withAlphaComponent(0.25).cgColor : nil
      }
    }
    if panel.superview == nil { addSubview(panel) }
    bar = panel
    window?.invalidateCursorRects(for: self)
  }
  private func makeToolbar() -> NSView {
    let panel = NSView(frame: CGRect(x: 0, y: 0, width: 552, height: 48))
    panel.wantsLayer = true
    panel.layer?.backgroundColor = NSColor(white: 0.16, alpha: 0.98).cgColor
    panel.layer?.cornerRadius = 9
    let names = [
      "icon_close_normal", "icon_rectangle", "icon_ellipse", "icon_line", "icon_arrow", "icon_pen",
      "mosaic", "icon_text", "add_Image", "", "icon_redo", "save_image", "",
    ]
    let tips = [
      "Cancel", "Rectangle", "Oval", "Line", "Arrow", "Pen", "Mosaic", "Add text", "Add Image",
      "Color", "Undo", "Save ( Cmd + S )", "Copy ( Cmd + C )",
    ]
    for i in names.indices {
      let b = NSButton(frame: CGRect(x: 6 + 39 * i, y: 4, width: i == 12 ? 72 : 38, height: 40))
      b.isBordered = false
      b.tag = i
      b.target = self
      b.action = #selector(action(_:))
      b.toolTip = tr(tips[i])
      b.wantsLayer = true
      b.layer?.cornerRadius = 6
      if i == 12 {
        b.title = "OK"
        b.font = .boldSystemFont(ofSize: 15)
        b.layer?.backgroundColor = NSColor(red: 0.91, green: 0.99, blue: 0.4, alpha: 1).cgColor
      } else if i == 9 {
        b.title = "●"
        b.font = .systemFont(ofSize: 24)
        b.contentTintColor = color
      } else {
        b.image = icon(names[i])
        b.imagePosition = .imageOnly
      }
      panel.addSubview(b)
    }
    return panel
  }
  @objc func action(_ sender: NSButton) {
    let i = sender.tag
    if i == 10 && textField != nil {
      endText(commit: false)
      return
    }
    if i != 9 { endText(commit: i != 0) }
    switch i {
    case 0: app.dismiss()
    case 9:
      let m = NSMenu()
      for (j, name) in ["🔴", "🟡", "🟢", "🔵", "⚪", "⚫", "1 px", "3 px", "6 px", "10 px"].enumerated()
      {
        if j == 6 { m.addItem(.separator()) }
        let item = m.addItem(withTitle: name, action: #selector(style(_:)), keyEquivalent: "")
        item.target = self
        item.tag = j
      }
      m.popUp(positioning: nil, at: .zero, in: sender)
    case 10: undoMark()
    case 11: save()
    case 12: copyShot()
    default:
      if i == 8 && tool != 8 {
        let open = NSOpenPanel()
        open.allowedContentTypes = [.image]
        open.level = .screenSaver
        guard open.runModal() == .OK, let url = open.url, let image = NSImage(contentsOf: url)
        else { return }
        picture = image
      }
      tool = tool == i ? 0 : i
      if tool != 8 { picture = nil }
      toolbar()
      if tool == 7 { beginText(at: CGPoint(x: area.midX, y: area.midY)) }
    }
  }
  @objc func style(_ item: NSMenuItem) {
    if item.tag < 6 {
      color =
        [NSColor.systemRed, .systemYellow, .systemGreen, .systemBlue, .white, .black][item.tag]
    } else {
      width = [1, 3, 6, 10][item.tag - 6]
    }
    toolbar()
    if textField != nil { beginText(at: textOrigin) }
  }
  func result() -> NSBitmapImageRep? {
    guard !area.isEmpty else { return nil }
    // CGImage uses a top-left origin. Avoid drawing the desktop again for a plain crop.
    if marks.isEmpty {
      let pixels = CGRect(
        x: area.minX * scale, y: (bounds.height - area.maxY) * scale,
        width: area.width * scale, height: area.height * scale)
      guard let crop = source.cropping(to: pixels) else { return nil }
      return NSBitmapImageRep(cgImage: crop)
    }
    guard
      let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(area.width * scale),
        pixelsHigh: Int(area.height * scale), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
      let ctx = NSGraphicsContext(bitmapImageRep: rep)
    else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    ctx.cgContext.scaleBy(x: scale, y: scale)
    ctx.cgContext.translateBy(x: -area.minX, y: -area.minY)
    paint()
    NSGraphicsContext.restoreGraphicsState()
    return rep
  }
  func copyShot() {
    guard let rep = result(), ClipboardPNG.publish(rep, to: .general) else {
      NSSound.beep()
      return
    }
    app.dismiss()
  }
  private(set) var savePanel: NSSavePanel?

  func save() {
    guard !area.isEmpty, savePanel == nil, !app.busy else { return }
    endText(commit: true)
    app.busy = true
    // A system file dialog can be hosted outside our high-level capture windows.
    // Hide every display's overlay until the user finishes choosing a file.
    let visible = app.overlays.filter { $0.isVisible }
    visible.forEach { $0.orderOut(nil) }
    NSApp.activate(ignoringOtherApps: true)
    let panel = NSSavePanel()
    savePanel = panel
    panel.allowedContentTypes = [.png]
    panel.canCreateDirectories = true
    panel.nameFieldStringValue = "Screenshot \(Int(Date().timeIntervalSince1970)).png"
    let formats = NSPopUpButton(frame: CGRect(x: 0, y: 0, width: 150, height: 28))
    formats.addItems(withTitles: ["PNG", "JPG", "PDF"])
    formats.target = self
    formats.action = #selector(formatChanged(_:))
    panel.accessoryView = formats
    panel.begin { [self] response in
      let url = savePanel?.url
      savePanel = nil
      Task { @MainActor in
        defer { app.busy = false }
        if response == .OK, let url {
          do {
            try await writeScreenshot(to: url)
            app.dismiss()
            return
          } catch {
            warn("Не удалось сохранить снимок.\n" + error.localizedDescription)
          }
        }
        visible.forEach { $0.orderFront(nil) }
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(self)
      }
    }

  }
  func writeScreenshot(to url: URL) async throws {
    guard let image = result()?.cgImage else { throw CocoaError(.fileWriteUnknown) }
    try await Export.write(image, to: url)
  }

  @objc func formatChanged(_ sender: NSPopUpButton) {
    guard let panel = savePanel else { return }
    let type = [UTType.png, .jpeg, .pdf][sender.indexOfSelectedItem]
    let name = (panel.nameFieldStringValue as NSString).deletingPathExtension
    panel.allowedContentTypes = [type]
    panel.nameFieldStringValue = name + "." + type.preferredFilenameExtension!
  }
}
