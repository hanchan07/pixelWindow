import AppKit

final class HelpWindowController: NSWindowController {
    init() {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 470, height: 450),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = "PixelWindow Help"
        window.minSize = CGSize(width: 340, height: 270)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.center()

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let text = NSTextView(frame: CGRect(origin: .zero, size: window.contentLayoutRect.size))
        text.isEditable = false
        text.isVerticallyResizable = true
        text.autoresizingMask = [.width]
        text.textContainer?.widthTracksTextView = true
        text.textContainerInset = NSSize(width: 22, height: 18)
        text.textStorage?.setAttributedString(Self.instructions())
        scroll.documentView = text
        window.contentView = scroll

        super.init(window: window)
    }

    required init?(coder: NSCoder) {
        fatalError("PixelWindow creates its help window programmatically")
    }

    private static func instructions() -> NSAttributedString {
        let text = NSMutableAttributedString()
        let headingStyle: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
            .foregroundColor: NSColor.labelColor,
        ]
        let bodyStyle: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13),
            .foregroundColor: NSColor.labelColor,
        ]
        let sections = [
            ("Move and resize", "Drag the middle to move. Drag any edge or corner to resize. Use the arrow keys to move by 1 point. Hold Option to resize or Shift to move or resize by 5 points."),
            ("Adjust the overlay", "Scroll over the ruler or open Opacity to see the current percentage, choose a preset, or reset to 40%. Use Color to change the selected ruler. Use Keep On Top to float that ruler above ordinary windows. Full Screen fills the current display. Press Esc to restore the previous size."),
            ("Customize ticks", "Choose Classic under Tick Style to give all unnumbered ticks the same length. Under Tick Contrast, Automatic picks one color for each ruler. Automatic (Local) follows the brightness under individual ticks, border segments, and letters. Both Automatic modes use Screen Recording access."),
            ("Measure and copy", "Ticks and presets use macOS points. The center readout also shows backing pixels on Retina displays when there is room. Use Copy in the Ruler menu to copy dimensions in either unit."),
            ("Manage rulers", "Right-click or Control-click a ruler to open its menu. Command-N duplicates the active ruler. Double-click a ruler or press Command-W to close it."),
        ]
        for (heading, body) in sections {
            text.append(NSAttributedString(string: heading + "\n", attributes: headingStyle))
            text.append(NSAttributedString(string: body + "\n\n", attributes: bodyStyle))
        }
        return text
    }
}
