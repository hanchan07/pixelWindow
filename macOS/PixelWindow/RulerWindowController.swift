import AppKit

private final class RulerWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

struct RulerWindowState: Codable {
    let frame: CGRect
    let opacity: CGFloat
    let color: RulerColor
    let keepsOnTop: Bool
    let frameBeforeFullScreen: CGRect?
}

final class RulerWindowController: NSWindowController, NSWindowDelegate {
    static let defaultOpacity: CGFloat = 0.4

    weak var appDelegate: AppDelegate?
    private let rulerView = RulerView()
    private var frameBeforeFullScreen: CGRect?
    private(set) var compactReadout: DimensionsHUD?
    private(set) var opacity: CGFloat
    private(set) var color: RulerColor
    private(set) var keepsOnTop: Bool
    private(set) var lastAutomaticTone: TickTone?

    var fillsScreen: Bool { frameBeforeFullScreen != nil }
    var fullScreenMenuTitle: String { fillsScreen ? "Exit Full Screen" : "Full Screen" }
    var opacityPercent: Int { Int((opacity * 100).rounded()) }

    var sessionState: RulerWindowState? {
        guard let window else { return nil }
        return RulerWindowState(frame: window.frame, opacity: opacity, color: color, keepsOnTop: keepsOnTop,
                                frameBeforeFullScreen: frameBeforeFullScreen)
    }

    init(frame: CGRect, opacity: CGFloat, color: RulerColor, appDelegate: AppDelegate,
         keepsOnTop: Bool = false, frameBeforeFullScreen: CGRect? = nil) {
        self.opacity = Self.clampedOpacity(opacity)
        self.color = color
        self.appDelegate = appDelegate
        self.keepsOnTop = keepsOnTop
        self.frameBeforeFullScreen = frameBeforeFullScreen

        let ruler = RulerWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        ruler.title = "PixelWindow"
        ruler.isOpaque = false
        ruler.backgroundColor = .clear
        ruler.hasShadow = false
        ruler.isReleasedWhenClosed = false
        ruler.isRestorable = false
        ruler.isMovable = false
        ruler.level = keepsOnTop ? .floating : .normal
        ruler.minSize = CGSize(width: RulerGeometry.minimumSize, height: RulerGeometry.minimumSize)
        ruler.contentView = rulerView
        ruler.initialFirstResponder = rulerView

        super.init(window: ruler)
        ruler.delegate = self
        rulerView.controller = self
        rulerView.palette = color.palette
        rulerView.setAccessibilityElement(true)
        rulerView.setAccessibilityRole(.group)
        rulerView.setAccessibilityLabel("Screen ruler")
    }

    required init?(coder: NSCoder) {
        fatalError("PixelWindow creates ruler windows programmatically")
    }

    func show() {
        guard let window else { return }
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(rulerView)
        updateReadout()
    }

    func changeOpacity(by delta: CGFloat) {
        setOpacity(opacity + delta)
    }

    func setOpacity(_ value: CGFloat) {
        let newOpacity = Self.clampedOpacity(value)
        guard newOpacity != opacity else { return }
        opacity = newOpacity
        rulerView.needsDisplay = true
    }

    private static func clampedOpacity(_ value: CGFloat) -> CGFloat {
        min(1, max(0.08, value))
    }

    func setColor(_ color: RulerColor) {
        self.color = color
        rulerView.palette = color.palette
    }

    func setTickStyle(_ style: RulerTickStyle) {
        rulerView.tickStyle = style
    }

    func setTickTone(_ tone: TickTone) {
        lastAutomaticTone = nil
        setContrast(tickTone: tone, automatic: false)
    }

    func setAutomaticTickTone(_ tone: TickTone?) {
        if let tone { lastAutomaticTone = tone }
        setContrast(tickTone: lastAutomaticTone ?? .dark, automatic: true)
    }

    func setLocalAutomaticContrast(_ contrast: LocalRulerContrast, compactTone: TickTone?) {
        if let tone = contrast.backdrop.tone(in: contrast.sample, previous: lastAutomaticTone) {
            lastAutomaticTone = tone
        }
        setContrast(tickTone: lastAutomaticTone ?? .dark, automatic: true, local: contrast)
        if let compactTone { compactReadout?.textColor = compactTone == .light ? .white : .black }
    }

    private func setContrast(tickTone: TickTone, automatic: Bool, local: LocalRulerContrast? = nil) {
        rulerView.setContrast(tickTone: tickTone, automatic: automatic, local: local)
        compactReadout?.textColor = rulerView.textColor
    }

    func toggleKeepOnTop() {
        keepsOnTop.toggle()
        window?.level = keepsOnTop ? .floating : .normal
    }

    func toggleFullScreen() {
        guard let window else { return }
        if let previousFrame = frameBeforeFullScreen {
            frameBeforeFullScreen = nil
            window.setFrame(previousFrame, display: true)
        } else if let screen = window.screen ?? NSScreen.main {
            frameBeforeFullScreen = window.frame
            window.setFrame(screen.frame, display: true)
        }

        window.invalidateCursorRects(for: rulerView)
        updateReadout()
    }

    func applyPreset(_ preset: RulerPreset) {
        guard let window else { return }
        if fillsScreen { toggleFullScreen() }
        window.setFrame(RulerGeometry.resizedFrame(window.frame, to: preset.size), display: true)
    }

    func copy(_ dimension: CopyDimension, to pasteboard: NSPasteboard) {
        let value = dimension.value(points: rulerView.pointDimensions, backing: rulerView.backingDimensions)
        pasteboard.clearContents()
        pasteboard.setString(String(value), forType: .string)
    }

    func handleKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let resizes = flags.contains(.option) || flags.contains(.control)
        if flags.contains(.control) && event.charactersIgnoringModifiers?.lowercased() == "n" {
            appDelegate?.newRuler(from: self)
            return true
        }
        if event.charactersIgnoringModifiers == "\u{1b}", fillsScreen {
            toggleFullScreen()
            return true
        }
        guard !fillsScreen, let window, let key = event.specialKey else { return false }

        let step: CGFloat = flags.contains(.shift) ? 5 : 1
        let edge: RulerEdges
        let delta: CGPoint
        switch key {
        case .leftArrow: (edge, delta) = (.left, CGPoint(x: -step, y: 0))
        case .rightArrow: (edge, delta) = (.right, CGPoint(x: step, y: 0))
        case .upArrow: (edge, delta) = (.top, CGPoint(x: 0, y: step))
        case .downArrow: (edge, delta) = (.bottom, CGPoint(x: 0, y: -step))
        default: return false
        }

        let frame = window.frame
        let newFrame: CGRect
        if resizes {
            newFrame = RulerGeometry.resizedFrame(frame, to: CGSize(width: frame.width + delta.x, height: frame.height - delta.y))
        } else if flags.contains(.command) {
            newFrame = RulerGeometry.draggedFrame(from: frame, edges: edge, delta: delta)
        } else {
            newFrame = frame.offsetBy(dx: delta.x, dy: delta.y)
        }
        window.setFrame(newFrame, display: true)
        return true
    }

    func windowDidBecomeKey(_ notification: Notification) {
        appDelegate?.activeRuler = self
    }

    func windowDidResize(_ notification: Notification) {
        window?.invalidateCursorRects(for: rulerView)
        updateReadout()
    }

    func windowDidMove(_ notification: Notification) {
        rulerView.needsDisplay = true
    }

    func windowDidChangeBackingProperties(_ notification: Notification) {
        updateReadout()
    }

    func windowDidChangeScreen(_ notification: Notification) {
        updateReadout()
    }

    func windowWillClose(_ notification: Notification) {
        compactReadout?.close()
        compactReadout = nil
        appDelegate?.remove(self)
    }

    func screenConfigurationDidChange() {
        if fillsScreen, let screen = window?.screen ?? NSScreen.main {
            window?.setFrame(screen.frame, display: true)
        }
        updateReadout()
    }

    private func updateReadout() {
        rulerView.needsDisplay = true
        rulerView.setAccessibilityValue(rulerView.pointReadout)

        if rulerView.needsCompactReadout {
            if compactReadout == nil {
                compactReadout = DimensionsHUD(textColor: rulerView.textColor)
            }
            compactReadout?.text = rulerView.pointReadout
        } else if let hud = compactReadout {
            hud.close()
            compactReadout = nil
        }

        appDelegate?.layoutReadouts()
    }
}

final class DimensionsHUD: NSPanel {
    static let size = CGSize(width: 132, height: 30)
    private let label = NSTextField(labelWithString: "")

    var text: String {
        get { label.stringValue }
        set { label.stringValue = newValue }
    }

    var textColor: NSColor {
        get { label.textColor ?? .black }
        set { label.textColor = newValue }
    }

    init(textColor: NSColor) {
        super.init(contentRect: CGRect(origin: .zero, size: Self.size), styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        backgroundColor = .clear
        isOpaque = false
        isReleasedWhenClosed = false
        level = .floating
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        isExcludedFromWindowsMenu = true

        let container = NSView(frame: CGRect(origin: .zero, size: Self.size))
        label.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        label.textColor = textColor
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -6),
        ])
        contentView = container
    }
}
