import AppKit
import CoreText

final class RulerView: NSView {
    private struct Drag {
        let mouse: CGPoint
        let frame: CGRect
        let edges: RulerEdges
    }

    weak var controller: RulerWindowController?
    var palette = RulerColor.orange.palette {
        didSet { needsDisplay = true }
    }
    var tickStyle: RulerTickStyle = .standard {
        didSet {
            if tickStyle != oldValue { needsDisplay = true }
        }
    }
    private var tickTone: TickTone = .twoTone
    private var localContrast: LocalRulerContrast?
    private(set) var textColor: NSColor = .black
    private var drag: Drag?
    private var scrollRemainder: CGFloat = 0

    private let tickFont = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .medium)
    private let readoutFont = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
    private let secondaryFont = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium)

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { false }

    var pointDimensions: RulerDimensions { RulerDimensions(bounds.size) }
    var backingDimensions: RulerDimensions { RulerDimensions(convertToBacking(bounds).size) }
    var pointReadout: String { "\(pointDimensions.text) pt" }
    private var pixelReadout: String { "\(backingDimensions.text) px" }

    var needsCompactReadout: Bool {
        bounds.width < max(70, primaryText.size().width + 18) || bounds.height < 30
    }

    private var primaryText: NSAttributedString { styled(pointReadout, font: readoutFont) }
    private var secondaryText: NSAttributedString { styled(pixelReadout, font: secondaryFont) }

    func setContrast(tickTone: TickTone, automatic: Bool, local: LocalRulerContrast? = nil) {
        let textColor = automatic && tickTone == .light ? NSColor.white : .black
        guard tickTone != self.tickTone || textColor != self.textColor || local != nil || localContrast != nil else { return }
        self.tickTone = tickTone
        self.textColor = textColor
        localContrast = local
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        NSColor.clear.setFill()
        dirtyRect.fill(using: .copy)
        guard let controller else { return }

        palette.fill.withAlphaComponent(controller.opacity).setFill()
        bounds.fill()

        let lineWidth = 1 / (window?.backingScaleFactor ?? 1)
        drawBorder(lineWidth: lineWidth)
        drawTicks(horizontal: true, lineWidth: lineWidth)
        drawTicks(horizontal: false, lineWidth: lineWidth)
        if !needsCompactReadout {
            drawReadout()
        }
    }

    private func drawBorder(lineWidth: CGFloat) {
        let top = CGRect(x: 0, y: 0, width: bounds.width, height: lineWidth)
        let left = CGRect(x: 0, y: lineWidth, width: lineWidth, height: bounds.height - 2 * lineWidth)
        drawBorderSide(top, horizontal: true, lightEdge: .minXEdge)
        drawBorderSide(top.offsetBy(dx: 0, dy: bounds.height - lineWidth), horizontal: true, lightEdge: .maxXEdge)
        drawBorderSide(left, horizontal: false, lightEdge: .maxYEdge)
        drawBorderSide(left.offsetBy(dx: bounds.width - lineWidth, dy: 0), horizontal: false, lightEdge: .minYEdge)
    }

    private func drawBorderSide(_ rect: CGRect, horizontal: Bool, lightEdge: CGRectEdge) {
        guard localContrast != nil else {
            drawMark(rect, lightEdge: lightEdge)
            return
        }
        let light = NSBezierPath()
        let dark = NSBezierPath()
        let length = horizontal ? rect.width : rect.height
        for offset in stride(from: CGFloat.zero, to: length, by: 5) {
            let segmentLength = min(5, length - offset)
            let segment = horizontal
                ? CGRect(x: rect.minX + offset, y: rect.minY, width: segmentLength, height: rect.height)
                : CGRect(x: rect.minX, y: rect.minY + offset, width: rect.width, height: segmentLength)
            let tone = localTone(over: segment.insetBy(dx: -2, dy: -2)) ?? tickTone
            (tone == .light ? light : dark).appendRect(segment)
        }
        NSColor.white.setFill()
        light.fill()
        NSColor.black.setFill()
        dark.fill()
    }

    private func drawTicks(horizontal: Bool, lineWidth: CGFloat) {
        let length = horizontal ? bounds.width : bounds.height
        let depth = horizontal ? bounds.height : bounds.width
        let leadingEdge: CGRectEdge = horizontal ? .minYEdge : .minXEdge
        let trailingEdge: CGRectEdge = horizontal ? .maxYEdge : .maxXEdge
        for position in stride(from: 10, to: Int(length.rounded(.up)), by: 5) {
            let offset = CGFloat(position)
            let lengthInPoints = min(tickStyle.length(at: position), depth / 3)
            let tickLength = (lengthInPoints / lineWidth).rounded(.down) * lineWidth
            let leading = horizontal
                ? CGRect(x: offset, y: 0, width: lineWidth, height: tickLength)
                : CGRect(x: 0, y: offset, width: tickLength, height: lineWidth)
            let trailing = horizontal
                ? leading.offsetBy(dx: 0, dy: depth - tickLength)
                : leading.offsetBy(dx: depth - tickLength, dy: 0)
            drawMark(leading, lightEdge: leadingEdge)
            drawMark(trailing, lightEdge: trailingEdge)

            guard position.isMultiple(of: 50), depth >= 33 else { continue }
            let label = styled(String(position), font: tickFont)
            let labelSize = label.size()
            let origin = horizontal
                ? CGPoint(x: offset - labelSize.width / 2, y: tickLength + 3)
                : CGPoint(x: tickLength + 3, y: offset - labelSize.height / 2)
            let labelFrame = CGRect(origin: origin, size: labelSize)
            if bounds.contains(labelFrame) {
                drawLabel(label, at: origin)
            }
        }
    }

    private func drawMark(_ rect: CGRect, lightEdge: CGRectEdge) {
        guard !rect.isEmpty else { return }
        let pixel = min(rect.width, rect.height)
        let tone = localTone(over: rect.insetBy(dx: -2, dy: -2)) ?? tickTone
        switch tone {
        case .light, .dark:
            (tone == .light ? NSColor.white : .black).setFill()
            rect.fill()
            return
        case .twoTone:
            break
        }

        let start: CGPoint
        switch lightEdge {
        case .minXEdge: start = CGPoint(x: rect.minX, y: rect.midY)
        case .maxXEdge: start = CGPoint(x: rect.maxX, y: rect.midY)
        case .minYEdge: start = CGPoint(x: rect.midX, y: rect.minY)
        case .maxYEdge: start = CGPoint(x: rect.midX, y: rect.maxY)
        }
        let end = CGPoint(x: 2 * rect.midX - start.x, y: 2 * rect.midY - start.y)
        let stroke = NSBezierPath()
        stroke.move(to: start)
        stroke.line(to: end)
        stroke.lineWidth = pixel
        stroke.lineCapStyle = .butt

        // Opposite dash phases alternate colors without moving the measurement line.
        let pattern = [pixel, pixel]
        stroke.setLineDash(pattern, count: pattern.count, phase: 0)
        NSColor.white.setStroke()
        stroke.stroke()
        stroke.setLineDash(pattern, count: pattern.count, phase: pixel)
        NSColor.black.setStroke()
        stroke.stroke()
    }

    private func drawReadout() {
        let primary = primaryText
        let secondary = secondaryText
        let showsBacking = pointDimensions != backingDimensions
            && bounds.height >= 72
            && bounds.width >= secondary.size().width + 30
        let contentWidth = showsBacking ? max(primary.size().width, secondary.size().width) : primary.size().width
        let contentHeight = primary.size().height + (showsBacking ? secondary.size().height + 2 : 0)
        let content = readoutFrame(for: CGSize(width: contentWidth, height: contentHeight))
        drawLabel(primary, at: CGPoint(x: content.midX - primary.size().width / 2, y: content.minY))
        if showsBacking {
            drawLabel(secondary, at: CGPoint(x: content.midX - secondary.size().width / 2,
                                            y: content.minY + primary.size().height + 2))
        }
    }

    func readoutFrame(for size: CGSize) -> CGRect {
        let centered = CGRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2,
                              width: size.width, height: size.height)
        guard let window, let screen = window.screen else { return centered }

        let visible = bounds.intersection(convert(window.convertFromScreen(screen.visibleFrame), from: nil))
        if !visible.contains(centered.insetBy(dx: -8, dy: -5)),
           visible.width >= size.width + 16, visible.height >= size.height + 10 {
            return centered.offsetBy(dx: visible.midX - bounds.midX, dy: visible.midY - bounds.midY)
        }
        return centered
    }

    private func styled(_ text: String, font: NSFont) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: textColor])
    }

    private func localTone(over rect: CGRect) -> TickTone? {
        guard let localContrast, let window else { return nil }
        return localContrast.tone(over: window.convertToScreen(convert(rect, to: nil)))
    }

    private func drawLabel(_ label: NSAttributedString, at origin: CGPoint) {
        guard localContrast != nil else {
            label.draw(at: origin)
            return
        }
        let line = CTLineCreateWithAttributedString(label)
        let colored = NSMutableAttributedString(attributedString: label)
        let height = label.size().height
        var index = 0
        for character in label.string {
            let count = String(character).utf16.count
            if !character.isWhitespace {
                let left = CTLineGetOffsetForStringIndex(line, index, nil)
                let right = CTLineGetOffsetForStringIndex(line, index + count, nil)
                let rect = CGRect(x: origin.x + left, y: origin.y, width: max(right - left, 1), height: height)
                if let tone = localTone(over: rect) {
                    colored.addAttribute(.foregroundColor, value: tone == .light ? NSColor.white : .black,
                                         range: NSRange(location: index, length: count))
                }
            }
            index += count
        }
        colored.draw(at: origin)
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        guard controller?.fillsScreen == false else { return }
        let horizontalGrip = min(RulerGeometry.grip, bounds.width / 2)
        let verticalGrip = min(RulerGeometry.grip, bounds.height / 2)
        let left = CGRect(x: 0, y: 0, width: horizontalGrip, height: bounds.height)
        let right = left.offsetBy(dx: bounds.maxX - horizontalGrip, dy: 0)
        let top = CGRect(x: horizontalGrip, y: 0, width: bounds.width - 2 * horizontalGrip, height: verticalGrip)
        let bottom = top.offsetBy(dx: 0, dy: bounds.maxY - verticalGrip)
        let center = bounds.insetBy(dx: horizontalGrip, dy: verticalGrip)

        for rect in [left, right] where !rect.isEmpty {
            addCursorRect(rect, cursor: .resizeLeftRight)
        }
        for rect in [top, bottom] where !rect.isEmpty {
            addCursorRect(rect, cursor: .resizeUpDown)
        }
        if !center.isEmpty {
            addCursorRect(center, cursor: .openHand)
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            if let menu = menu(for: event) {
                NSMenu.popUpContextMenu(menu, with: event, for: self)
            }
            return
        }

        guard let window, let controller else { return }
        window.makeFirstResponder(self)
        if event.clickCount == 2 {
            controller.close()
            return
        }
        guard !controller.fillsScreen else { return }

        let point = convert(event.locationInWindow, from: nil)
        let edges = RulerGeometry.edges(at: point, in: bounds.size)
        drag = Drag(mouse: window.convertPoint(toScreen: event.locationInWindow), frame: window.frame, edges: edges)
        if edges.isEmpty { NSCursor.closedHand.push() }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window, let drag else { return }
        let point = window.convertPoint(toScreen: event.locationInWindow)
        let delta = CGPoint(x: point.x - drag.mouse.x, y: point.y - drag.mouse.y)
        let frame = RulerGeometry.draggedFrame(from: drag.frame, edges: drag.edges, delta: delta)
        window.setFrame(frame, display: true)
    }

    override func mouseUp(with event: NSEvent) {
        if drag?.edges.isEmpty == true { NSCursor.pop() }
        drag = nil
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        controller?.appDelegate?.makeContextMenu(for: controller)
    }

    override func scrollWheel(with event: NSEvent) {
        guard let controller, event.scrollingDeltaY != 0, event.momentumPhase.isEmpty else { return }
        if !event.hasPreciseScrollingDeltas {
            controller.changeOpacity(by: event.scrollingDeltaY > 0 ? 0.02 : -0.02)
            return
        }

        if event.phase.contains(.began) { scrollRemainder = 0 }
        scrollRemainder += event.scrollingDeltaY
        let steps = (scrollRemainder / 10).rounded(.towardZero)
        scrollRemainder -= steps * 10
        controller.changeOpacity(by: steps * 0.02)
    }

    override func keyDown(with event: NSEvent) {
        if controller?.handleKey(event) != true { super.keyDown(with: event) }
    }
}
