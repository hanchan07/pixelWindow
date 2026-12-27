import AppKit
import CoreText

final class RulerView: NSView {
    private struct Drag {
        let mouse: CGPoint
        let frame: CGRect
        let edges: RulerEdges
    }

    private struct Mark {
        let rect: CGRect
        let lightEdge: CGRectEdge
    }

    private struct Label {
        struct Glyph {
            let range: NSRange
            let rect: CGRect
        }

        let text: NSAttributedString
        let rect: CGRect
        let glyphs: [Glyph]

        init(_ text: NSAttributedString, at origin: CGPoint, size: CGSize, sampleGlyphs: Bool) {
            self.text = text
            rect = CGRect(origin: origin, size: size)
            guard sampleGlyphs else {
                glyphs = []
                return
            }
            let line = CTLineCreateWithAttributedString(text)
            var index = 0
            glyphs = text.string.compactMap { character in
                let count = character.utf16.count
                defer { index += count }
                guard !character.isWhitespace else { return nil }
                let left = CTLineGetOffsetForStringIndex(line, index, nil)
                let right = CTLineGetOffsetForStringIndex(line, index + count, nil)
                return Glyph(range: NSRange(location: index, length: count),
                             rect: CGRect(x: origin.x + left, y: origin.y,
                                          width: max(right - left, 1), height: size.height))
            }
        }
    }

    private struct DrawingLayout {
        var marks: [Mark] = []
        var labels: [Label] = []
    }

    private struct LayoutKey: Equatable {
        let bounds: CGRect
        let visibleRect: CGRect
        let windowFrame: CGRect?
        let workArea: CGRect?
        let lineWidth: CGFloat
        let tickStyle: RulerTickStyle
        let textColor: NSColor
    }

    private struct LocalDrawing {
        struct Colors: Equatable {
            let marks: [TickTone]
            let glyphs: [[TickTone]]
        }

        let key: LayoutKey
        let layout: DrawingLayout
        let colors: Colors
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
    private var localDrawing: LocalDrawing?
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
        let baseColorChanged = tickTone != self.tickTone || textColor != self.textColor
        let previous = localDrawing
        self.tickTone = tickTone
        self.textColor = textColor
        localContrast = local
        localDrawing = local.map { resolveLocalDrawing($0, key: layoutKey()) }
        if baseColorChanged || localDrawing?.key != previous?.key || localDrawing?.colors != previous?.colors {
            needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        NSColor.clear.setFill()
        dirtyRect.fill(using: .copy)
        guard let controller else { return }

        palette.fill.withAlphaComponent(controller.opacity).setFill()
        dirtyRect.fill()

        let key = layoutKey()
        if let localContrast, localDrawing?.key != key {
            localDrawing = resolveLocalDrawing(localContrast, key: key)
        }
        if let localDrawing {
            drawSolidMarks(localDrawing.layout.marks, colors: localDrawing.colors.marks, in: dirtyRect)
            for (label, colors) in zip(localDrawing.layout.labels, localDrawing.colors.glyphs)
            where label.rect.intersects(dirtyRect) {
                drawLabel(label, colors: colors)
            }
        } else {
            let layout = makeLayout(visible: key.visibleRect.intersection(dirtyRect), lineWidth: key.lineWidth, local: false)
            if tickTone == .twoTone {
                for mark in layout.marks { drawAlternatingMark(mark) }
            } else {
                (tickTone == .light ? NSColor.white : .black).setFill()
                let marks = NSBezierPath()
                for mark in layout.marks { marks.appendRect(mark.rect) }
                marks.fill()
            }
            for label in layout.labels { label.text.draw(at: label.rect.origin) }
        }
    }

    private func layoutKey() -> LayoutKey {
        let visible: CGRect
        if let window, window.isVisible {
            visible = NSScreen.screens.reduce(CGRect.null) { area, screen in
                let part = bounds.intersection(convert(window.convertFromScreen(screen.frame), from: nil))
                return area.union(part)
            }
        } else {
            visible = bounds
        }
        return LayoutKey(bounds: bounds, visibleRect: visible, windowFrame: window?.frame,
                         workArea: window?.screen?.visibleFrame, lineWidth: 1 / (window?.backingScaleFactor ?? 1),
                         tickStyle: tickStyle, textColor: textColor)
    }

    private func makeLayout(visible: CGRect, lineWidth: CGFloat, local: Bool) -> DrawingLayout {
        var layout = DrawingLayout()
        guard !visible.isEmpty else { return layout }
        let top = CGRect(x: 0, y: 0, width: bounds.width, height: lineWidth)
        let left = CGRect(x: 0, y: lineWidth, width: lineWidth, height: bounds.height - 2 * lineWidth)
        let borders: [(rect: CGRect, edge: CGRectEdge, horizontal: Bool)] = [
            (top, .minXEdge, true), (top.offsetBy(dx: 0, dy: bounds.height - lineWidth), .maxXEdge, true),
            (left, .maxYEdge, false), (left.offsetBy(dx: bounds.width - lineWidth, dy: 0), .minYEdge, false),
        ]
        for border in borders where border.rect.intersects(visible) {
            if local {
                let rect = border.rect
                let clipped = rect.intersection(visible)
                let length = border.horizontal ? rect.width : rect.height
                let start = border.horizontal ? clipped.minX - rect.minX : clipped.minY - rect.minY
                let end = border.horizontal ? clipped.maxX - rect.minX : clipped.maxY - rect.minY
                for offset in stride(from: (start / 5).rounded(.down) * 5, to: end, by: 5) {
                    let segmentLength = min(5, length - offset)
                    let segment = border.horizontal
                        ? CGRect(x: rect.minX + offset, y: rect.minY, width: segmentLength, height: rect.height)
                        : CGRect(x: rect.minX, y: rect.minY + offset, width: rect.width, height: segmentLength)
                    layout.marks.append(Mark(rect: segment, lightEdge: border.edge))
                }
            } else {
                layout.marks.append(Mark(rect: border.rect, lightEdge: border.edge))
            }
        }
        appendTicks(horizontal: true, lineWidth: lineWidth, visible: visible, local: local, to: &layout)
        appendTicks(horizontal: false, lineWidth: lineWidth, visible: visible, local: local, to: &layout)
        if !needsCompactReadout { appendReadout(visible: visible, local: local, to: &layout) }
        return layout
    }

    private func appendTicks(horizontal: Bool, lineWidth: CGFloat, visible: CGRect, local: Bool,
                             to layout: inout DrawingLayout) {
        let length = horizontal ? bounds.width : bounds.height
        let depth = horizontal ? bounds.height : bounds.width
        let leadingEdge: CGRectEdge = horizontal ? .minYEdge : .minXEdge
        let trailingEdge: CGRectEdge = horizontal ? .maxYEdge : .maxXEdge
        let labelSize = styled(String(Int(length.rounded(.up))), font: tickFont).size()
        let padding = (horizontal ? labelSize.width : labelSize.height) / 2 + lineWidth
        let lower = horizontal ? visible.minX : visible.minY
        let upper = horizontal ? visible.maxX : visible.maxY
        let start = max(10, Int(((lower - padding) / 5).rounded(.down)) * 5)
        let end = Int(min(length, upper + padding).rounded(.up))
        for position in stride(from: start, to: end, by: 5) {
            let offset = CGFloat(position)
            let lengthInPoints = min(tickStyle.length(at: position), depth / 3)
            let tickLength = (lengthInPoints / lineWidth).rounded(.down) * lineWidth
            let leading = horizontal
                ? CGRect(x: offset, y: 0, width: lineWidth, height: tickLength)
                : CGRect(x: 0, y: offset, width: tickLength, height: lineWidth)
            let trailing = horizontal
                ? leading.offsetBy(dx: 0, dy: depth - tickLength)
                : leading.offsetBy(dx: depth - tickLength, dy: 0)
            if leading.intersects(visible) { layout.marks.append(Mark(rect: leading, lightEdge: leadingEdge)) }
            if trailing.intersects(visible) { layout.marks.append(Mark(rect: trailing, lightEdge: trailingEdge)) }

            guard position.isMultiple(of: 50), depth >= 33 else { continue }
            let label = styled(String(position), font: tickFont)
            let labelSize = label.size()
            let origin = horizontal
                ? CGPoint(x: offset - labelSize.width / 2, y: tickLength + 3)
                : CGPoint(x: tickLength + 3, y: offset - labelSize.height / 2)
            let labelFrame = CGRect(origin: origin, size: labelSize)
            if bounds.contains(labelFrame), labelFrame.intersects(visible) {
                layout.labels.append(Label(label, at: origin, size: labelSize, sampleGlyphs: local))
            }
        }
    }

    private func drawAlternatingMark(_ mark: Mark) {
        let rect = mark.rect
        guard !rect.isEmpty else { return }
        let pixel = min(rect.width, rect.height)

        let start: CGPoint
        switch mark.lightEdge {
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

    private func appendReadout(visible: CGRect, local: Bool, to layout: inout DrawingLayout) {
        let primary = primaryText
        let secondary = secondaryText
        let showsBacking = pointDimensions != backingDimensions
            && bounds.height >= 72
            && bounds.width >= secondary.size().width + 30
        let contentWidth = showsBacking ? max(primary.size().width, secondary.size().width) : primary.size().width
        let contentHeight = primary.size().height + (showsBacking ? secondary.size().height + 2 : 0)
        let content = readoutFrame(for: CGSize(width: contentWidth, height: contentHeight))
        let primaryOrigin = CGPoint(x: content.midX - primary.size().width / 2, y: content.minY)
        if CGRect(origin: primaryOrigin, size: primary.size()).intersects(visible) {
            layout.labels.append(Label(primary, at: primaryOrigin, size: primary.size(), sampleGlyphs: local))
        }
        if showsBacking {
            let secondaryOrigin = CGPoint(x: content.midX - secondary.size().width / 2, y: content.minY + primary.size().height + 2)
            if CGRect(origin: secondaryOrigin, size: secondary.size()).intersects(visible) {
                layout.labels.append(Label(secondary, at: secondaryOrigin, size: secondary.size(), sampleGlyphs: local))
            }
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

    private func resolveLocalDrawing(_ contrast: LocalRulerContrast, key: LayoutKey) -> LocalDrawing {
        let layout: DrawingLayout
        if let localDrawing, localDrawing.key == key {
            layout = localDrawing.layout
        } else {
            layout = makeLayout(visible: key.visibleRect, lineWidth: key.lineWidth, local: true)
        }
        let transform = window.map { window in
            let origin = window.convertPoint(toScreen: convert(.zero, to: nil))
            let x = window.convertPoint(toScreen: convert(CGPoint(x: 1, y: 0), to: nil))
            let y = window.convertPoint(toScreen: convert(CGPoint(x: 0, y: 1), to: nil))
            return CGAffineTransform(a: x.x - origin.x, b: x.y - origin.y,
                                     c: y.x - origin.x, d: y.y - origin.y, tx: origin.x, ty: origin.y)
        }
        func tone(over rect: CGRect) -> TickTone? {
            guard let transform else { return nil }
            return contrast.tone(over: rect.applying(transform))
        }
        let defaultGlyphTone: TickTone = textColor == .white ? .light : .dark
        let colors = LocalDrawing.Colors(
            marks: layout.marks.map { tone(over: $0.rect.insetBy(dx: -2, dy: -2)) ?? tickTone },
            glyphs: layout.labels.map { $0.glyphs.map { tone(over: $0.rect) ?? defaultGlyphTone } }
        )
        return LocalDrawing(key: key, layout: layout, colors: colors)
    }

    private func drawSolidMarks(_ marks: [Mark], colors: [TickTone], in dirtyRect: CGRect) {
        let light = NSBezierPath()
        let dark = NSBezierPath()
        for (mark, color) in zip(marks, colors) where mark.rect.intersects(dirtyRect) {
            (color == .light ? light : dark).appendRect(mark.rect)
        }
        NSColor.white.setFill()
        light.fill()
        NSColor.black.setFill()
        dark.fill()
    }

    private func drawLabel(_ label: Label, colors: [TickTone]) {
        let colored = NSMutableAttributedString(attributedString: label.text)
        let defaultGlyphTone: TickTone = textColor == .white ? .light : .dark
        for (glyph, tone) in zip(label.glyphs, colors) where tone != defaultGlyphTone {
            colored.addAttribute(.foregroundColor, value: tone == .light ? NSColor.white : .black, range: glyph.range)
        }
        colored.draw(at: label.rect.origin)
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
