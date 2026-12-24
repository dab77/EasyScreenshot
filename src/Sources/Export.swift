import AppKit
import ImageIO
import UniformTypeIdentifiers

enum Export {
  static func encoded(_ image: CGImage, as type: UTType) -> Data? {
    let buffer = NSMutableData()
    guard
      let destination = CGImageDestinationCreateWithData(
        buffer, type.identifier as CFString, 1, nil)
    else { return nil }
    let options =
      type == .jpeg ? [kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary : nil
    CGImageDestinationAddImage(destination, image, options)
    guard CGImageDestinationFinalize(destination) else { return nil }
    return buffer as Data
  }

  static func write(_ image: CGImage, to url: URL) async throws {
    try await Task.detached(priority: .userInitiated) {
      let data: Data?
      switch url.pathExtension.lowercased() {
      case "png": data = encoded(image, as: .png)
      case "jpg", "jpeg": data = encoded(image, as: .jpeg)
      case "pdf":
        let buffer = NSMutableData()
        var page = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        guard let consumer = CGDataConsumer(data: buffer),
          let context = CGContext(consumer: consumer, mediaBox: &page, nil)
        else {
          throw CocoaError(.fileWriteUnknown)
        }
        context.beginPDFPage(nil)
        context.draw(image, in: page)
        context.endPDFPage()
        context.closePDF()
        data = buffer as Data
      default: throw CocoaError(.fileWriteInvalidFileName)
      }
      guard let data, !data.isEmpty else { throw CocoaError(.fileWriteUnknown) }
      try data.write(to: url, options: .atomic)
    }.value
  }
}

// The system owns an immediately usable TIFF even if the app exits before a PNG request.
// The worker only prepares the promised representation, never rewrites the clipboard.
final class ClipboardPNG: NSObject, NSPasteboardItemDataProvider {
  private let ready = DispatchGroup()
  private var png: Data?

  private init(image: CGImage) {
    super.init()
    DispatchQueue.global(qos: .userInitiated).async(group: ready) { [self] in
      png = Export.encoded(image, as: .png)
    }
  }

  static func publish(_ rep: NSBitmapImageRep, to board: NSPasteboard) -> Bool {
    guard let image = rep.cgImage else { return false }
    let item = NSPasteboardItem()
    if let tiff = rep.tiffRepresentation(using: .none, factor: 1) {
      guard item.setData(tiff, forType: .tiff),
        item.setDataProvider(ClipboardPNG(image: image), forTypes: [.png])
      else { return false }
    } else {
      guard let data = Export.encoded(image, as: .png), item.setData(data, forType: .png) else {
        return false
      }
    }
    board.clearContents()
    return board.writeObjects([item])
  }

  func pasteboard(
    _ pasteboard: NSPasteboard?, item: NSPasteboardItem,
    provideDataForType type: NSPasteboard.PasteboardType
  ) {
    guard type == .png else { return }
    ready.wait()
    if let png { item.setData(png, forType: .png) }
  }
}
