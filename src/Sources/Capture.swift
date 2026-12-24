import AppKit
import ScreenCaptureKit

// Cache only display descriptors, never screen contents or lists of other apps.
@MainActor
final class DisplayCapture {
  private var displays = [CGDirectDisplayID: SCDisplay]()
  private var generation = 0

  func invalidate() {
    generation += 1
    displays.removeAll()
  }

  func capture() async throws -> [(NSScreen, CGImage)] {
    for attempt in 0...1 {
      let version = generation
      do {
        if displays.isEmpty {
          let content = try await SCShareableContent.excludingDesktopWindows(
            true, onScreenWindowsOnly: true)
          guard version == generation else { continue }
          for display in content.displays { displays[display.displayID] = display }
        }
        let screens = NSScreen.screens
        let results = try await withThrowingTaskGroup(of: (Int, CGImage).self) { group in
          for (index, screen) in screens.enumerated() {
            guard
              let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")]
                as? UInt32,
              let display = displays[id]
            else {
              if attempt == 0 { throw CocoaError(.fileReadUnknown) }
              continue
            }
            let size = screen.convertRectToBacking(screen.frame).size
            group.addTask {
              let filter = SCContentFilter(display: display, excludingWindows: [])
              let config = SCStreamConfiguration()
              config.width = Int(size.width)
              config.height = Int(size.height)
              config.showsCursor = false
              let image = try await SCScreenshotManager.captureImage(
                contentFilter: filter, configuration: config)
              return (index, image)
            }
          }
          var images = [(Int, CGImage)]()
          for try await image in group { images.append(image) }
          return images
        }
        if version == generation {
          return results.sorted { $0.0 < $1.0 }.map { (screens[$0.0], $0.1) }
        }
      } catch {
        invalidate()
        if attempt == 1 || Task.isCancelled { throw error }
      }
    }
    return []
  }
}
