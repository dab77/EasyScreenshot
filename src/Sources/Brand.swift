import AppKit

func brandIcon(_ side: CGFloat) -> NSImage {
  guard let url = assets.url(forResource: "AppIcon", withExtension: "icns"),
        let image = NSImage(contentsOf: url) else { return menuIcon() }
  image.size = NSSize(width: side, height: side)
  return image
}

func menuIcon() -> NSImage {
  let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
    NSColor.black.set()
    let corners = NSBezierPath()
    corners.lineWidth = 1.8
    corners.lineCapStyle = .round
    let flash = NSBezierPath()
    flash.move(to: CGPoint(x: 9, y: 3))
    for (dx, dy) in [(1.0, -1.0), (1, 1), (-1, 1), (-1, -1)] {
      func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: 9 + dx*x, y: 9 + dy*y)
      }
      corners.move(to: point(3, 7.5))
      corners.line(to: point(5, 7.5))
      corners.curve(to: point(7.5, 5), controlPoint1: point(6.6, 7.5), controlPoint2: point(7.5, 6.6))
      corners.line(to: point(7.5, 3))
      if dx == dy {
        flash.curve(to: point(0, 6), controlPoint1: point(1.7, 0.9), controlPoint2: point(0.9, 1.7))
      } else {
        flash.curve(to: point(6, 0), controlPoint1: point(0.9, 1.7), controlPoint2: point(1.7, 0.9))
      }
    }
    corners.stroke()
    flash.close()
    flash.fill()
    return true
  }
  image.isTemplate = true
  return image
}
