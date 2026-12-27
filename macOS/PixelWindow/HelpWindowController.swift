import AppKit

final class HelpWindowController: NSWindowController {
    init() {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 540, height: 560),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = "PixelWindow Help"
        window.minSize = CGSize(width: 340, height: 270)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.center()

        let scroll = NSScrollView(frame: CGRect(origin: .zero, size: window.contentLayoutRect.size))
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let text = NSTextView(frame: CGRect(origin: .zero, size: scroll.contentSize))
        text.isEditable = false
        text.isVerticallyResizable = true
        text.isHorizontallyResizable = false
        text.autoresizingMask = [.width]
        text.textContainer?.widthTracksTextView = true
        text.textContainer?.lineFragmentPadding = 0
        text.textContainerInset = NSSize(width: 24, height: 20)
        scroll.documentView = text
        window.contentView = scroll
        text.textStorage?.setAttributedString(Self.instructions())

        super.init(window: window)
    }

    required init?(coder: NSCoder) {
        fatalError("PixelWindow creates its help window programmatically")
    }

    private static func instructions() -> NSAttributedString {
        let text = NSMutableAttributedString()
        let headingParagraph = NSMutableParagraphStyle()
        headingParagraph.paragraphSpacingBefore = 15
        headingParagraph.paragraphSpacing = 7
        let bulletParagraph = NSMutableParagraphStyle()
        bulletParagraph.headIndent = 16
        bulletParagraph.tabStops = [NSTextTab(textAlignment: .left, location: 16)]
        bulletParagraph.paragraphSpacing = 7
        bulletParagraph.lineSpacing = 2

        let headingStyle: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 15, weight: .semibold),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: headingParagraph,
        ]
        let bodyStyle: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: bulletParagraph,
        ]
        var labelStyle = bodyStyle
        labelStyle[.font] = NSFont.systemFont(ofSize: 13, weight: .semibold)

        let sections: [(String, [(String, String)])] = [
            ("Move and resize", [
                ("Move", "Drag inside the ruler or press an arrow key to move one point."),
                ("Resize", "Drag an edge or corner, or hold Option and press an arrow key. Hold Shift to move or resize in five-point steps."),
                ("Expand one edge", "Hold Command and press an arrow key to expand in that direction by one point while the opposite edge stays fixed. Add Shift to expand by five points."),
                ("Full Screen", "Fill the current display. Press Escape to restore the previous size and position."),
            ]),
            ("Tick Contrast", [
                ("Two-Tone", "The default for everyday use. Adjacent pixels alternate pure black and white along each tick and border, so it works well over both light and dark content. This results in a lighter color tick, if the ticks are too light use one of the other modes listed below."),
                ("Automatic", "Picks one color for the entire ruler based on the overall brightness behind it. The ticks, borders, and text switch together to white over dark content or black over light content."),
                ("Automatic (Local)", "Checks brightness in smaller areas. Individual ticks, border segments, and letters can switch between black and white independently. Use this when the ruler crosses light and dark areas."),
                ("Light", "Uses solid white ticks and borders. Useful over a dark background."),
                ("Dark", "Uses solid black ticks and borders. Useful over a light background."),
                ("Screen Recording", "Both Automatic modes require macOS Screen Recording access to check brightness. If access is unavailable, PixelWindow uses your last manual contrast choice."),
            ]),
            ("Customize the ruler", [
                ("Opacity", "Scroll over the ruler, or open Opacity to see the current percentage, choose a preset, or reset to 40%."),
                ("Color", "Change the selected ruler’s fill color. Classic uses the original purple."),
                ("Keep On Top", "Keep this ruler above ordinary windows."),
                ("Tick Style", "Choose Classic to give all ticks between numbered marks the same length."),
            ]),
            ("Measure and copy", [
                ("Units", "Ticks and size presets use macOS points. On Retina displays, the readout shows backing pixels too when there’s room."),
                ("Presets", "Choose a standard size from Presets (pt)."),
                ("Copy", "Copy the ruler’s width or height in points or backing pixels."),
            ]),
            ("Manage rulers", [
                ("Ruler commands", "Use the Ruler menu, or right-click or Control-click a ruler."),
                ("Duplicate", "Press Command-N to duplicate the active ruler."),
                ("Close", "Double-click a ruler or press Command-W."),
                ("Reopen", "After you quit and reopen PixelWindow, the rulers you left open return with their saved settings."),
            ]),
        ]
        for (heading, items) in sections {
            text.append(NSAttributedString(string: heading + "\n", attributes: headingStyle))
            for (label, description) in items {
                text.append(NSAttributedString(string: "•\t", attributes: bodyStyle))
                text.append(NSAttributedString(string: label, attributes: labelStyle))
                text.append(NSAttributedString(string: "\u{2002}\(description)\n", attributes: bodyStyle))
            }
        }
        return text
    }
}
