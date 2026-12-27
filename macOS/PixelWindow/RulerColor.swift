import AppKit

enum RulerColor: String, CaseIterable {
    case orange, classic, blue, green, red, gray

    struct Palette {
        let fill: NSColor
        let ink: NSColor
        let badge: NSColor

        init(fill: NSColor, ink: NSColor, badge: NSColor) {
            self.fill = fill
            self.ink = ink
            self.badge = badge
        }

        init(fill: UInt32, ink: UInt32, badge: UInt32) {
            self.init(fill: Self.sRGB(fill), ink: Self.sRGB(ink), badge: Self.sRGB(badge))
        }

        private static func sRGB(_ rgb: UInt32) -> NSColor {
            NSColor(srgbRed: CGFloat((rgb >> 16) & 0xff) / 255,
                    green: CGFloat((rgb >> 8) & 0xff) / 255,
                    blue: CGFloat(rgb & 0xff) / 255,
                    alpha: 1)
        }
    }

    var title: String { rawValue.capitalized }

    var palette: Palette {
        switch self {
        case .orange:
            Palette(fill: NSColor(srgbRed: 1, green: 0.82, blue: 0.45, alpha: 1),
                    ink: NSColor(srgbRed: 0.16, green: 0.11, blue: 0.08, alpha: 1),
                    badge: NSColor(srgbRed: 1, green: 0.96, blue: 0.86, alpha: 1))
        case .classic:
            Palette(fill: 0x8597F3, ink: 0x242743, badge: 0xEEF0FF)
        case .blue:
            Palette(fill: 0x59B7EF, ink: 0x132B40, badge: 0xE7F6FF)
        case .green:
            Palette(fill: 0x6BC78B, ink: 0x172F20, badge: 0xEAF8EE)
        case .red:
            Palette(fill: 0xF47878, ink: 0x421B25, badge: 0xFFEBED)
        case .gray:
            Palette(fill: 0xAEB5BF, ink: 0x21262D, badge: 0xF1F3F5)
        }
    }

    var swatch: NSImage {
        let colors = palette
        return NSImage(size: CGSize(width: 13, height: 13), flipped: false) { rect in
            let circle = NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1))
            colors.fill.setFill()
            circle.fill()
            colors.ink.withAlphaComponent(0.5).setStroke()
            circle.lineWidth = 1
            circle.stroke()
            return true
        }
    }
}
