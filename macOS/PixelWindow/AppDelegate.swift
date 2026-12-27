import AppKit
import OSLog
import ScreenCaptureKit

private enum DockIcon: String, CaseIterable {
    case followRulerColor, orange, purple, blue, green, red, gray

    var title: String { self == .followRulerColor ? "Follow Ruler Color" : rawValue.capitalized }

    func resourceName(for rulerColor: RulerColor) -> String {
        let rulerIconColor = rulerColor == .classic ? "purple" : rulerColor.rawValue
        let iconColor = self == .followRulerColor ? rulerIconColor : rawValue
        return "PixelWindow\(iconColor.capitalized)"
    }
}

private struct RulerSession: Codable {
    let rulers: [RulerWindowState]
    let activeRulerIndex: Int?
}

private enum AutomaticContrastStatus {
    case idle, permissionRequired, starting, running, failed, userStopped
}

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSMenuItemValidation {
    private let defaults: UserDefaults
    private static let rulerColorKey = "rulerColor"
    private static let dockIconKey = "dockIcon"
    private static let tickStyleKey = "tickStyle"
    private static let contrastKey = "tickContrast"
    private static let automaticContrastKey = "automaticContrastMode"
    private static let resumeAutomaticKey = "resumeAutomaticAfterScreenRecordingAccess"
    private static let rulerSessionKey = "rulerSession"
    private static let opacityMenuIdentifier = NSUserInterfaceItemIdentifier("rulerOpacity")
    private static let contrastLog = Logger(subsystem: "local.pixelwindow", category: "Automatic Contrast")
    private var manualContrast: TickContrast
    private var tickStyle: RulerTickStyle
    private var dockIcon: DockIcon
    private var displayedDockIconResource: String?
    private var selectedAutomaticMode: TickContrast?
    private var requestedScreenRecordingThisLaunch = false
    private var automaticStatus = AutomaticContrastStatus.idle
    private var samplingTask: Task<Void, Never>?
    private var rulers: [RulerWindowController] = []
    private lazy var help = HelpWindowController()
    weak var activeRuler: RulerWindowController? {
        didSet { updateDockIcon() }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let savedContrast = defaults.string(forKey: Self.contrastKey).flatMap(TickContrast.init(rawValue:)) ?? .twoTone
        manualContrast = savedContrast.isAutomatic ? .twoTone : savedContrast
        tickStyle = defaults.string(forKey: Self.tickStyleKey).flatMap(RulerTickStyle.init(rawValue:)) ?? .standard
        dockIcon = defaults.string(forKey: Self.dockIconKey).flatMap(DockIcon.init(rawValue:)) ?? .followRulerColor
        super.init()
    }

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
        withExtendedLifetime(delegate) {}
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMainMenu()
        restoreRulers()
        if rulers.isEmpty { newRuler(from: nil) }
        updateDockIcon()
        restoreAutomaticPreference()
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(activeSpaceDidChange(_:)),
                                                          name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        NSApp.activate()
        DispatchQueue.main.async { [weak self] in self?.resumeAutomaticIfAllowed() }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        resumeAutomaticIfAllowed()
    }

    func applicationDidUnhide(_ notification: Notification) {
        resumeAutomaticIfAllowed()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) {
        samplingTask?.cancel()
        let openRulers = rulers.compactMap { ruler in ruler.sessionState.map { (ruler, $0) } }
        let session = RulerSession(rulers: openRulers.map(\.1),
                                   activeRulerIndex: openRulers.firstIndex { $0.0 === activeRuler })
        if let data = try? PropertyListEncoder().encode(session) {
            defaults.set(data, forKey: Self.rulerSessionKey)
        }
    }

    func applicationDidHide(_ notification: Notification) {
        pauseAutomatic()
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        pauseAutomatic()
        if automaticStatus == .failed { automaticStatus = .idle }
        for ruler in rulers { ruler.screenConfigurationDidChange() }
        resumeAutomaticIfAllowed()
    }

    @objc private func activeSpaceDidChange(_ notification: Notification) {
        if let mode = selectedAutomaticMode, captureRegions(for: mode).isEmpty { pauseAutomatic() }
        resumeAutomaticIfAllowed()
    }

    func newRuler(from source: RulerWindowController?) {
        let sourceFrame = source?.window?.frame
        let screen = source?.window?.screen ?? NSScreen.main
        let workArea = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1200, height: 800)
        let size = sourceFrame?.size ?? CGSize(width: 300, height: 300)
        let left = sourceFrame.map { $0.minX + 20 } ?? workArea.minX + 50
        let top = sourceFrame.map { $0.maxY - 20 } ?? workArea.maxY - 50
        let visibleWidth = min(size.width, 40)
        let visibleHeight = min(size.height, 40)
        let frame = CGRect(
            x: min(max(left, workArea.minX), workArea.maxX - visibleWidth),
            y: max(min(top, workArea.maxY), workArea.minY + visibleHeight) - size.height,
            width: size.width,
            height: size.height
        )
        let savedColor = defaults.string(forKey: Self.rulerColorKey).flatMap(RulerColor.init(rawValue:))
        openRuler(frame: frame, opacity: source?.opacity ?? RulerWindowController.defaultOpacity,
                  color: source?.color ?? savedColor ?? .orange)
        resumeAutomaticIfAllowed()
    }

    private func restoreRulers() {
        guard let data = defaults.data(forKey: Self.rulerSessionKey),
              let session = try? PropertyListDecoder().decode(RulerSession.self, from: data) else { return }
        let mainArea = NSScreen.main?.visibleFrame
        let workAreas = [mainArea].compactMap { $0 } + NSScreen.screens.map(\.visibleFrame).filter { $0 != mainArea }
        var restoredActiveRuler: RulerWindowController?
        for (index, state) in session.rulers.enumerated() {
            guard RulerGeometry.isValidFrame(state.frame), state.opacity.isFinite else { continue }
            let previousFrame = state.frameBeforeFullScreen.flatMap { frame in
                RulerGeometry.isValidFrame(frame) ? RulerGeometry.reachableFrame(frame, in: workAreas) : nil
            }
            let ruler = openRuler(frame: RulerGeometry.reachableFrame(state.frame, in: workAreas),
                                  opacity: state.opacity, color: state.color,
                                  keepsOnTop: state.keepsOnTop, frameBeforeFullScreen: previousFrame)
            if index == session.activeRulerIndex { restoredActiveRuler = ruler }
        }
        if let restoredActiveRuler {
            restoredActiveRuler.show()
            activeRuler = restoredActiveRuler
        }
    }

    @discardableResult
    private func openRuler(frame: CGRect, opacity: CGFloat, color: RulerColor, keepsOnTop: Bool = false,
                           frameBeforeFullScreen: CGRect? = nil) -> RulerWindowController {
        let ruler = RulerWindowController(frame: frame, opacity: opacity, color: color, appDelegate: self,
                                          keepsOnTop: keepsOnTop, frameBeforeFullScreen: frameBeforeFullScreen)
        rulers.append(ruler)
        ruler.setTickStyle(tickStyle)
        if automaticStatus == .running {
            ruler.setAutomaticTickTone(nil)
        } else {
            ruler.setTickTone(manualContrast.fallback)
        }
        ruler.show()
        if ruler.fillsScreen { ruler.screenConfigurationDidChange() }
        return ruler
    }

    func remove(_ ruler: RulerWindowController) {
        rulers.removeAll { $0 === ruler }
        if activeRuler === ruler { activeRuler = rulers.last }
        layoutReadouts()
        if rulers.isEmpty { pauseAutomatic() }
    }

    func layoutReadouts() {
        let gap: CGFloat = 4
        let size = DimensionsHUD.size
        var counts: [NSNumber: Int] = [:]

        for ruler in rulers {
            guard let hud = ruler.compactReadout,
                  let screen = ruler.window?.screen ?? NSScreen.main,
                  let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                continue
            }
            let area = screen.visibleFrame
            let index = counts[number, default: 0]
            counts[number] = index + 1
            let rows = max(1, Int((area.height - gap) / (size.height + gap)))
            let left = area.minX + gap + CGFloat(index / rows) * (size.width + gap)
            let bottom = area.maxY - gap - size.height - CGFloat(index % rows) * (size.height + gap)
            hud.setFrameOrigin(CGPoint(x: left, y: bottom))
            if !hud.isVisible { hud.orderFrontRegardless() }
        }
    }

    private func showManualContrast() {
        for ruler in rulers { ruler.setTickTone(manualContrast.fallback) }
    }

    private func pauseAutomatic() {
        guard let samplingTask, automaticStatus != .userStopped else { return }
        samplingTask.cancel()
        automaticStatus = .idle
        showManualContrast()
    }

    private func requestAutomatic(_ mode: TickContrast) {
        let previousSelection = selectedAutomaticMode
        selectedAutomaticMode = mode
        defaults.set(mode.rawValue, forKey: Self.automaticContrastKey)
        if automaticStatus == .failed || automaticStatus == .userStopped { automaticStatus = .idle }
        resumeAutomaticIfAllowed()
        guard automaticStatus == .permissionRequired else { return }

        // macOS may grant access immediately or offer to quit and reopen the app.
        let isSwitchingPendingMode = requestedScreenRecordingThisLaunch
            && previousSelection != nil && previousSelection != mode
        guard !isSwitchingPendingMode else { return }
        requestedScreenRecordingThisLaunch = true
        resumeAutomaticIfAllowed(accessGranted: CGRequestScreenCaptureAccess())
    }

    private func restoreAutomaticPreference() {
        let savedMode = defaults.string(forKey: Self.automaticContrastKey).flatMap(TickContrast.init(rawValue:))
        let pendingMode = defaults.string(forKey: Self.resumeAutomaticKey).flatMap(TickContrast.init(rawValue:))
            ?? (defaults.bool(forKey: Self.resumeAutomaticKey) ? .automatic : nil)
        defaults.removeObject(forKey: Self.resumeAutomaticKey)
        guard let mode = savedMode ?? pendingMode, mode.isAutomatic else { return }
        selectedAutomaticMode = mode
        if savedMode == nil { defaults.set(mode.rawValue, forKey: Self.automaticContrastKey) }
    }

    private func resumeAutomaticIfAllowed(accessGranted: Bool = false) {
        guard let mode = selectedAutomaticMode, automaticStatus != .failed, automaticStatus != .userStopped,
              samplingTask == nil, !NSApp.isHidden, !captureRegions(for: mode).isEmpty else { return }
        guard accessGranted || CGPreflightScreenCaptureAccess() else {
            automaticStatus = .permissionRequired
            return
        }
        automaticStatus = .starting
        samplingTask = Task { [weak self] in
            guard let self else { return }
            let status = await sampleAutomaticContrast()
            samplingTask = nil
            if !Task.isCancelled {
                automaticStatus = status
                showManualContrast()
            }
            // Recheck visibility after the old stream has finished stopping.
            if Task.isCancelled || status == .idle { resumeAutomaticIfAllowed() }
        }
    }

    private func captureRegions(for mode: TickContrast) -> [CGDirectDisplayID: RulerCaptureRegion] {
        var frames: [CGRect] = []
        for ruler in rulers {
            guard let window = ruler.window, window.isVisible, window.isOnActiveSpace else { continue }
            frames.append(window.frame)
            if mode == .localAutomatic, let readout = ruler.compactReadout, readout.isVisible, readout.isOnActiveSpace {
                frames.append(readout.frame)
            }
        }
        let displays = NSScreen.screens.compactMap { screen in displayID(for: screen).map { ($0, screen.frame) } }
        return RulerCaptureRegion.regions(for: frames, on: displays)
    }

    private func sampleAutomaticContrast() async -> AutomaticContrastStatus {
        var captures: [CGDirectDisplayID: RulerScreenCapture] = [:]
        var problem: String?
        var endStatus = AutomaticContrastStatus.failed
        do {
            // Let ScreenCaptureKit check its actual access once, rather than starting a second permission request.
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            try Task.checkCancellation()
            guard let ownApp = content.applications.first(where: {
                $0.processID == ProcessInfo.processInfo.processIdentifier
            }) else {
                Self.contrastLog.error("Could not find the PixelWindow overlay in shareable content")
                return .failed
            }

            let frameDeadline = ContinuousClock.now + .seconds(6)
            while !Task.isCancelled {
                if let stopped = captures.values.first(where: \.didStop) {
                    if let error = stopped.stopError {
                        if (error as? SCStreamError)?.code == .userStopped {
                            endStatus = .userStopped
                        } else {
                            let failure = error as NSError
                            problem = "\(failure.domain) \(failure.code)"
                        }
                    }
                    break
                }
                guard let mode = selectedAutomaticMode else { break }
                let regions = captureRegions(for: mode)
                guard !regions.isEmpty else {
                    endStatus = .idle
                    break
                }
                for id in captures.keys.filter({ regions[$0] == nil }) {
                    await captures.removeValue(forKey: id)?.stop()
                }
                for (id, region) in regions {
                    try Task.checkCancellation()
                    if let capture = captures[id] {
                        try await capture.update(to: region)
                    } else if let display = content.displays.first(where: { $0.displayID == id }) {
                        let filter = SCContentFilter(display: display, excludingApplications: [ownApp], exceptingWindows: [])
                        let capture = RulerScreenCapture()
                        captures[id] = capture
                        try await capture.start(filter: filter, region: region)
                    }
                }

                try Task.checkCancellation()
                if captures.values.contains(where: { $0.frame != nil }) {
                    automaticStatus = .running
                } else if automaticStatus == .starting, ContinuousClock.now > frameDeadline {
                    problem = "Screen capture started, but no frames arrived for the ruler."
                    break
                }
                if selectedAutomaticMode == mode {
                    for ruler in rulers { updateContrast(for: ruler, mode: mode, captures: captures) }
                }
                try await Task.sleep(for: .milliseconds(400))
            }
        } catch {
            if !Task.isCancelled {
                let failure = error as NSError
                problem = "\(failure.domain) \(failure.code)"
            }
        }

        if !Task.isCancelled { automaticStatus = endStatus }
        for capture in captures.values { await capture.stop() }
        if !Task.isCancelled, let problem {
            Self.contrastLog.error("Automatic contrast stopped: \(problem, privacy: .public)")
        }
        return endStatus
    }

    private func updateContrast(for ruler: RulerWindowController, mode: TickContrast,
                                captures: [CGDirectDisplayID: RulerScreenCapture]) {
        guard let window = ruler.window,
              let sample = contrastSample(for: window, fill: ruler.color.palette.fill,
                                          opacity: ruler.opacity, captures: captures) else {
            if automaticStatus == .running { ruler.setAutomaticTickTone(nil) }
            return
        }
        if mode == .localAutomatic {
            let compactTone = ruler.compactReadout.flatMap {
                contrastSample(for: $0, fill: .black, opacity: 0, captures: captures)?.tone(over: $0.frame)
            }
            ruler.setLocalAutomaticContrast(sample, compactTone: compactTone)
        } else {
            ruler.setAutomaticTickTone(sample.uniformTone(previous: ruler.lastAutomaticTone))
        }
    }

    private func contrastSample(for window: NSWindow, fill: NSColor, opacity: CGFloat,
                                captures: [CGDirectDisplayID: RulerScreenCapture]) -> LocalRulerContrast? {
        guard window.isVisible, window.isOnActiveSpace else { return nil }
        let samples = captures.keys.sorted().compactMap { id -> LocalRulerContrast.Sample? in
            guard let capture = captures[id], let frame = capture.frame, let region = capture.region,
                  window.frame.intersects(region.area) else { return nil }
            let backdrop = RulerBackdrop(frame: window.frame, capturedArea: region.area, fill: fill, opacity: opacity)
            return LocalRulerContrast.Sample(backdrop: backdrop, frame: frame)
        }
        return samples.isEmpty ? nil : LocalRulerContrast(samples: samples)
    }

    private func displayID(for screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    private func installMainMenu() {
        let bar = NSMenu()
        let app = NSMenu(title: "PixelWindow")
        app.addItem(command("About PixelWindow", #selector(showAbout(_:))))
        let iconMenu = NSMenu(title: "Dock Icon")
        for icon in DockIcon.allCases {
            let item = command(icon.title, #selector(selectDockIcon(_:)))
            item.identifier = NSUserInterfaceItemIdentifier(icon.rawValue)
            iconMenu.addItem(item)
            if icon == .followRulerColor { iconMenu.addItem(.separator()) }
        }
        addMenu(iconMenu, to: app)
        app.addItem(.separator())
        app.addItem(withTitle: "Hide PixelWindow", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(.separator())
        app.addItem(withTitle: "Quit PixelWindow", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        addMenu(app, to: bar)

        let file = NSMenu(title: "File")
        file.addItem(command("New Ruler", #selector(showNewRuler(_:)), key: "n"))
        file.addItem(command("Close Window", #selector(closeWindow(_:)), key: "w"))
        addMenu(file, to: bar)

        let ruler = NSMenu(title: "Ruler")
        addRulerCommands(to: ruler, for: nil)
        addMenu(ruler, to: bar)

        let window = NSMenu(title: "Window")
        addMenu(window, to: bar)

        let help = NSMenu(title: "Help")
        help.addItem(command("PixelWindow Help", #selector(showHelp(_:))))
        addMenu(help, to: bar)
        NSApp.mainMenu = bar
        NSApp.windowsMenu = window
        NSApp.helpMenu = help
    }

    func makeContextMenu(for ruler: RulerWindowController?) -> NSMenu {
        let menu = NSMenu()
        menu.addItem(command("New Ruler", #selector(showNewRuler(_:)), ruler: ruler))
        menu.addItem(.separator())
        addRulerCommands(to: menu, for: ruler)
        menu.addItem(.separator())
        menu.addItem(command("Close Window", #selector(closeWindow(_:)), ruler: ruler))
        menu.addItem(withTitle: "Quit PixelWindow", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        menu.addItem(command("PixelWindow Help", #selector(showHelp(_:))))
        return menu
    }

    private func addRulerCommands(to menu: NSMenu, for ruler: RulerWindowController?) {
        menu.delegate = self
        let fullScreen = command("Full Screen", #selector(toggleFullScreen(_:)), key: ruler == nil ? "f" : "", ruler: ruler)
        fullScreen.keyEquivalentModifierMask = [.command, .control]
        menu.addItem(fullScreen)
        menu.addItem(command("Keep On Top", #selector(toggleKeepOnTop(_:)), ruler: ruler))

        let opacityMenu = NSMenu(title: "Opacity")
        for percent in [10, 25, 50, 75, 100] {
            let item = command("\(percent)%", #selector(selectOpacity(_:)), ruler: ruler)
            item.tag = percent
            opacityMenu.addItem(item)
        }
        opacityMenu.addItem(.separator())
        let defaultPercent = Int((RulerWindowController.defaultOpacity * 100).rounded())
        opacityMenu.addItem(command("Reset to Default (\(defaultPercent)%)", #selector(resetOpacity(_:)), ruler: ruler))
        let opacityItem = addMenu(opacityMenu, to: menu)
        opacityItem.identifier = Self.opacityMenuIdentifier
        opacityItem.representedObject = ruler

        let colorMenu = NSMenu(title: "Color")
        for color in RulerColor.allCases {
            let item = command(color.title, #selector(selectColor(_:)), ruler: ruler)
            item.identifier = NSUserInterfaceItemIdentifier(color.rawValue)
            item.image = color.swatch
            colorMenu.addItem(item)
        }
        addMenu(colorMenu, to: menu)

        let contrastMenu = NSMenu(title: "Tick Contrast")
        for mode in TickContrast.allCases {
            let item = command(mode.title, #selector(selectContrast(_:)))
            item.identifier = NSUserInterfaceItemIdentifier(mode.rawValue)
            contrastMenu.addItem(item)
        }
        addMenu(contrastMenu, to: menu)

        let styleMenu = NSMenu(title: "Tick Style")
        for style in RulerTickStyle.allCases {
            let item = command(style.title, #selector(selectTickStyle(_:)))
            item.identifier = NSUserInterfaceItemIdentifier(style.rawValue)
            styleMenu.addItem(item)
        }
        addMenu(styleMenu, to: menu)

        let presets = NSMenu(title: "Presets (pt)")
        for preset in RulerPreset.allCases {
            let item = command(preset.title, #selector(applyPreset(_:)), ruler: ruler)
            item.tag = preset.rawValue
            presets.addItem(item)
        }
        addMenu(presets, to: menu)

        let copy = NSMenu(title: "Copy")
        for dimension in CopyDimension.allCases {
            let item = command(dimension.title, #selector(copyDimension(_:)), ruler: ruler)
            item.tag = dimension.rawValue
            copy.addItem(item)
        }
        addMenu(copy, to: menu)
    }

    @discardableResult
    private func addMenu(_ submenu: NSMenu, to parent: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: submenu.title, action: nil, keyEquivalent: "")
        item.submenu = submenu
        parent.addItem(item)
        return item
    }

    private func command(_ title: String, _ action: Selector, key: String = "",
                         ruler: RulerWindowController? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        item.representedObject = ruler
        return item
    }

    private func targetRuler(for item: NSMenuItem) -> RulerWindowController? {
        (item.representedObject as? RulerWindowController) ?? activeRuler ?? rulers.last
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard let item = menu.items.first(where: { $0.identifier == Self.opacityMenuIdentifier }) else { return }
        item.title = targetRuler(for: item).map { "Opacity \($0.opacityPercent)%" } ?? "Opacity"
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        let ruler = targetRuler(for: menuItem)
        switch menuItem.action {
        case #selector(selectDockIcon(_:)):
            menuItem.state = dockIcon.rawValue == menuItem.identifier?.rawValue ? .on : .off
            return true
        case #selector(toggleFullScreen(_:)):
            menuItem.title = ruler?.fullScreenMenuTitle ?? "Full Screen"
        case #selector(toggleKeepOnTop(_:)):
            menuItem.state = ruler?.keepsOnTop == true ? .on : .off
        case #selector(selectOpacity(_:)):
            menuItem.state = ruler?.opacityPercent == menuItem.tag ? .on : .off
        case #selector(resetOpacity(_:)):
            break
        case #selector(selectColor(_:)):
            let isSelected = ruler.map { $0.color.rawValue == menuItem.identifier?.rawValue } ?? false
            menuItem.state = isSelected ? .on : .off
        case #selector(selectContrast(_:)):
            if let identifier = menuItem.identifier, let mode = TickContrast(rawValue: identifier.rawValue), mode.isAutomatic {
                if selectedAutomaticMode == mode, automaticStatus == .permissionRequired {
                    menuItem.title = "\(mode.title) (Screen Recording Required)"
                } else if selectedAutomaticMode == mode, automaticStatus == .starting {
                    menuItem.title = "Starting \(mode.title)…"
                } else {
                    menuItem.title = mode.title
                }
                menuItem.state = automaticStatus == .running && selectedAutomaticMode == mode ? .on : .off
                return !rulers.isEmpty && (samplingTask == nil || (automaticStatus == .running && selectedAutomaticMode != mode))
            }
            menuItem.state = automaticStatus != .running && manualContrast.rawValue == menuItem.identifier?.rawValue ? .on : .off
            return true
        case #selector(selectTickStyle(_:)):
            menuItem.state = tickStyle.rawValue == menuItem.identifier?.rawValue ? .on : .off
            return true
        case #selector(applyPreset(_:)), #selector(copyDimension(_:)):
            break
        case #selector(closeWindow(_:)):
            return menuItem.representedObject != nil || NSApp.keyWindow != nil
        default:
            return true
        }
        return ruler != nil
    }

    private func updateDockIcon() {
        let color = (activeRuler ?? rulers.last)?.color ?? .orange
        let resourceName = dockIcon.resourceName(for: color)
        guard resourceName != displayedDockIconResource,
              let url = Bundle.main.url(forResource: resourceName, withExtension: "icns"),
              let image = NSImage(contentsOf: url) else { return }
        NSApp.applicationIconImage = image
        displayedDockIconResource = resourceName
    }

    @objc private func selectDockIcon(_ sender: NSMenuItem) {
        guard let identifier = sender.identifier, let icon = DockIcon(rawValue: identifier.rawValue) else { return }
        dockIcon = icon
        defaults.set(icon.rawValue, forKey: Self.dockIconKey)
        updateDockIcon()
    }

    @objc private func showAbout(_ sender: NSMenuItem) {
        if let image = NSApp.applicationIconImage {
            NSApp.orderFrontStandardAboutPanel(options: [.applicationIcon: image])
        } else {
            NSApp.orderFrontStandardAboutPanel(sender)
        }
    }

    @objc private func showNewRuler(_ sender: NSMenuItem) {
        newRuler(from: targetRuler(for: sender))
    }

    @objc private func closeWindow(_ sender: NSMenuItem) {
        if let ruler = sender.representedObject as? RulerWindowController {
            ruler.close()
        } else {
            NSApp.keyWindow?.close()
        }
    }

    @objc private func toggleFullScreen(_ sender: NSMenuItem) {
        targetRuler(for: sender)?.toggleFullScreen()
    }

    @objc private func toggleKeepOnTop(_ sender: NSMenuItem) {
        targetRuler(for: sender)?.toggleKeepOnTop()
    }

    @objc private func selectOpacity(_ sender: NSMenuItem) {
        targetRuler(for: sender)?.setOpacity(CGFloat(sender.tag) / 100)
    }

    @objc private func resetOpacity(_ sender: NSMenuItem) {
        targetRuler(for: sender)?.setOpacity(RulerWindowController.defaultOpacity)
    }

    @objc private func selectColor(_ sender: NSMenuItem) {
        guard let identifier = sender.identifier, let color = RulerColor(rawValue: identifier.rawValue),
              let ruler = targetRuler(for: sender) else { return }
        ruler.setColor(color)
        defaults.set(color.rawValue, forKey: Self.rulerColorKey)
        updateDockIcon()
    }

    @objc private func selectContrast(_ sender: NSMenuItem) {
        guard let identifier = sender.identifier, let mode = TickContrast(rawValue: identifier.rawValue) else { return }
        if mode.isAutomatic {
            requestAutomatic(mode)
            return
        }
        manualContrast = mode
        selectedAutomaticMode = nil
        defaults.removeObject(forKey: Self.automaticContrastKey)
        defaults.set(mode.rawValue, forKey: Self.contrastKey)
        samplingTask?.cancel()
        automaticStatus = .idle
        showManualContrast()
    }

    @objc private func selectTickStyle(_ sender: NSMenuItem) {
        guard let identifier = sender.identifier, let style = RulerTickStyle(rawValue: identifier.rawValue) else { return }
        tickStyle = style
        defaults.set(style.rawValue, forKey: Self.tickStyleKey)
        for ruler in rulers { ruler.setTickStyle(style) }
    }

    @objc private func applyPreset(_ sender: NSMenuItem) {
        if let preset = RulerPreset(rawValue: sender.tag) { targetRuler(for: sender)?.applyPreset(preset) }
    }

    @objc private func copyDimension(_ sender: NSMenuItem) {
        if let dimension = CopyDimension(rawValue: sender.tag) {
            targetRuler(for: sender)?.copy(dimension, to: .general)
        }
    }

    @objc private func showHelp(_ sender: NSMenuItem) {
        help.showWindow(sender)
    }
}
