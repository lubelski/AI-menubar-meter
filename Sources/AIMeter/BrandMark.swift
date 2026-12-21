import AIMeterCore
import AppKit

/// Small monochrome marks that label each group of meters.
///
/// These are simplified drawings sized for a 9–12 pt slot, not the official artwork.
/// They only need to be told apart at a glance next to the bars.
enum BrandMark {
    /// Draws the mark filling `rect`, in the current fill and stroke color.
    static func draw(_ brand: Brand, in rect: NSRect, color: NSColor) {
        switch brand {
        case .anthropic: drawSpark(in: rect, color: color)
        case .openAI: drawKnot(in: rect, color: color)
        case .google: drawSparkle(in: rect, color: color)
        case .openRouter: drawFork(in: rect, color: color)
        }
    }

    /// A template image for SwiftUI, so the mark takes the surrounding foreground style.
    static func image(_ brand: Brand, size: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            draw(brand, in: rect, color: .black)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = brand.title
        return image
    }

    /// Claude's spark: a ring of near-equal rays from the center. The small, fixed
    /// variation in length keeps it organic rather than a geometric asterisk.
    private static func drawSpark(in rect: NSRect, color: NSColor) {
        let center = NSPoint(x: rect.midX, y: rect.midY)
        let outer = rect.width / 2
        let lengths: [CGFloat] = [1, 0.93, 0.97, 0.9, 1, 0.95, 0.92, 0.98, 0.94, 1, 0.91, 0.96]
        let rays = lengths.count
        let path = NSBezierPath()
        path.lineWidth = max(rect.width * 0.11, 0.9)
        path.lineCapStyle = .round
        for index in 0..<rays {
            let angle = CGFloat(index) / CGFloat(rays) * 2 * .pi + .pi / 2
            let length = lengths[index] * (outer - path.lineWidth / 2)
            path.move(to: center)
            path.line(to: NSPoint(x: center.x + cos(angle) * length, y: center.y + sin(angle) * length))
        }
        color.setStroke()
        path.stroke()
    }

    /// OpenAI's knot, reduced to six rounded links turned 60° apart around a hexagon.
    private static func drawKnot(in rect: NSRect, color: NSColor) {
        let center = NSPoint(x: rect.midX, y: rect.midY)
        let lineWidth = max(rect.width * 0.1, 0.9)
        let radius = rect.width / 2 - lineWidth / 2
        let linkWidth = radius * 0.62
        let linkLength = radius * 1.05
        let path = NSBezierPath()
        for index in 0..<6 {
            let link = NSBezierPath(
                roundedRect: NSRect(x: -linkWidth / 2, y: radius - linkLength, width: linkWidth, height: linkLength),
                xRadius: linkWidth / 2, yRadius: linkWidth / 2)
            var transform = AffineTransform(translationByX: center.x, byY: center.y)
            transform.rotate(byDegrees: CGFloat(index) * 60 + 30)
            transform.translate(x: radius * 0.22, y: 0)
            link.transform(using: transform)
            path.append(link)
        }
        path.lineWidth = lineWidth
        color.setStroke()
        path.stroke()
    }

    /// Gemini's four-pointed sparkle: a square with four quarter-circle cutouts meeting at sharp points.
    private static func drawSparkle(in rect: NSRect, color: NSColor) {
        let cx = rect.midX
        let cy = rect.midY
        let r = min(rect.width, rect.height) / 2
        // Quarter-circle cubic Bezier constant (1 - 0.55228 ≈ 0.448) produces the classic Gemini
        // silhouette with enough body to balance the neighboring logos at 10 pt in the menu bar.
        let k = r * 0.448
        let top = NSPoint(x: cx, y: cy + r)
        let right = NSPoint(x: cx + r, y: cy)
        let bottom = NSPoint(x: cx, y: cy - r)
        let left = NSPoint(x: cx - r, y: cy)

        let path = NSBezierPath()
        path.move(to: top)
        path.curve(to: right, controlPoint1: NSPoint(x: cx, y: cy + k), controlPoint2: NSPoint(x: cx + k, y: cy))
        path.curve(to: bottom, controlPoint1: NSPoint(x: cx + k, y: cy), controlPoint2: NSPoint(x: cx, y: cy - k))
        path.curve(to: left, controlPoint1: NSPoint(x: cx, y: cy - k), controlPoint2: NSPoint(x: cx - k, y: cy))
        path.curve(to: top, controlPoint1: NSPoint(x: cx - k, y: cy), controlPoint2: NSPoint(x: cx, y: cy + k))
        path.close()
        color.setFill()
        path.fill()
    }

    /// OpenRouter's routing mark, reduced to one line that splits into two arrows
    /// heading up-right and down-right.
    private static func drawFork(in rect: NSRect, color: NSColor) {
        let lineWidth = max(rect.width * 0.11, 0.9)
        let inset = lineWidth / 2
        let left = rect.minX + inset, right = rect.maxX - inset
        let top = rect.maxY - inset, bottom = rect.minY + inset
        let split = NSPoint(x: rect.minX + rect.width * 0.42, y: rect.midY)
        let head = rect.width * 0.28
        let path = NSBezierPath()
        path.lineWidth = lineWidth
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.move(to: NSPoint(x: left, y: rect.midY))
        path.line(to: split)
        for tipY in [top, bottom] {
            let tip = NSPoint(x: right, y: tipY)
            let toward: CGFloat = tipY > rect.midY ? -1 : 1
            path.move(to: split)
            path.curve(to: tip,
                       controlPoint1: NSPoint(x: split.x + rect.width * 0.2, y: rect.midY),
                       controlPoint2: NSPoint(x: tip.x - rect.width * 0.25, y: tip.y))
            // The arrowhead: one arm back along the top or bottom edge, one toward the middle.
            path.move(to: NSPoint(x: tip.x - head, y: tip.y))
            path.line(to: tip)
            path.line(to: NSPoint(x: tip.x - head * 0.3, y: tip.y + toward * head * 0.9))
        }
        color.setStroke()
        path.stroke()
    }
}
