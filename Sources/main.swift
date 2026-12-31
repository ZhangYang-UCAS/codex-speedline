import AppKit

extension NSColor {
    static var hudDark: Bool {
        NSAppearance.currentDrawing().bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    static var hudSecondary: NSColor {
        labelColor.withAlphaComponent(hudDark ? 0.72 : 0.68)
    }

    func hudAccent(shade: CGFloat, lift: CGFloat) -> NSColor {
        let dark = NSColor.hudDark
        return blended(withFraction: dark ? lift : shade, of: dark ? .white : .black) ?? self
    }
}

enum MetricTint: Equatable {
    case neutral, fast, rapid, warning, critical

    static func speed(_ value: Double?) -> Self {
        guard let value, value.isFinite, value >= 50 else { return .neutral }
        return value >= 200 ? .rapid : .fast
    }

    static func context(_ value: Double?) -> Self {
        guard let value, value.isFinite, value >= 85 else { return .neutral }
        return value >= 95 ? .critical : .warning
    }

    // Round normally except when rounding would display a threshold before it is reached.
    static func formatted(_ value: Double?, decimals: Int, tier: (Double?) -> Self) -> String {
        guard let value, value.isFinite else { return "—" }
        let scale = decimals == 0 ? 1.0 : 10.0
        let rounded = (value * scale).rounded() / scale
        let display = tier(value) == tier(rounded) ? rounded : floor(value * scale) / scale
        return String(format: "%.*f", decimals, display)
    }

    // Resolve inside the view's drawing appearance. System hues need more contrast at small sizes.
    var color: NSColor {
        let hue: NSColor
        let shade: CGFloat
        switch self {
        case .neutral: return .hudSecondary
        case .fast: hue = .systemGreen; shade = 0.44
        case .rapid: hue = .systemIndigo; shade = 0.14
        case .warning: hue = .systemOrange; shade = 0.40
        case .critical: hue = .systemRed; shade = 0.26
        }
        let lift: CGFloat = self == .rapid ? 0.45 : 0.22
        return hue.hudAccent(shade: shade, lift: lift)
    }
}

struct Reading: Decodable {
    var state = "waiting"
    var start: Double?
    var duration: Double?
    var round: Int?
    var steps: Int?
    var cached: Int?
    var total: Int?
    var input: Int?
    var output: Int?
    var speed: Double?
    var context: Double?
    var coverage: Double?
    var pinned = false
    var name: String?
    var model: String?
    var writes: Int?
    var reasoning: Int?
    var sessionTotal: Int?
    var sessionCostUSD: Double?
    var sessionInput: Int?
    var sessionCached: Int?
    var sessionSteps: Int?
    var sessionMeasured: Int?
    var sessionDecodeMs: Double?
    var sessionSpeed: Double?
    var sessionCoverage: Double?
    var measured: Int?
    var modelAndWaitMs: Double?
    var toolSumMs: Double?
    var compacting: Bool?
    var agents: Int?
    var agentTokens: Int?
    var used: Int?
    var capacity: Int?
    var contextRead: Int?
    var contextInput: Int?
    var contextOutput: Int?
    var modelMs: Double?
    var toolMs: Double?
    var toolCount: Int?
    var ttft: Double?
    var averageTTFT: Double?
    var ttftCount: Int?
    var peak: Double?
    var recent: Double?
    var samples: [SpeedSample]?

    var running: Bool { state == "running" }
    static func cachePercent(_ cached: Int?, _ input: Int?, decimals: Int = 1) -> String {
        guard let input, input > 0, let cached, (0...input).contains(cached) else { return "—" }
        if cached == input { return "100%" }
        let rate = 100 * Double(cached) / Double(input)
        // Keep partial hits below 100%, even in the compact bar.
        for digits in decimals...3 {
            let value = String(format: "%.*f", digits, rate)
            if value != String(format: "%.*f", digits, 100.0) { return value + "%" }
        }
        return "<100%"
    }

    static func lowCoverage(_ fraction: Double?) -> Bool {
        (fraction ?? 0) < 0.5
    }

    var sessionTint: MetricTint {
        Self.lowCoverage(sessionCoverage) ? .neutral : .speed(sessionSpeed)
    }

    var sessionRate: String {
        let speed = MetricTint.formatted(sessionSpeed, decimals: 0, tier: MetricTint.speed)
        return sessionSpeed != nil && Self.lowCoverage(sessionCoverage) ? "≈" + speed : speed
    }

    var elapsed: String {
        let seconds: Int
        if running, let start {
            seconds = max(0, Int(Date().timeIntervalSince1970 - start))
        } else if let duration {
            seconds = Int(duration / 1000)
        } else {
            return "—"
        }
        if seconds >= 3600 {
            return String(format: "%dh%02dm", seconds / 3600, seconds / 60 % 60)
        }
        if seconds >= 60 { return String(format: "%dm%02ds", seconds / 60, seconds % 60) }
        return "\(seconds)s"
    }

    static func count(_ value: Int?) -> String {
        guard let value else { return "—" }
        if value >= 999_500 { return String(format: "%.1fM", Double(value) / 1e6) }
        if value >= 1000 { return String(format: "%.0fK", Double(value) / 1000) }
        return String(value)
    }

    var placeholder: String? {
        switch state {
        case "noLocal": return localized("state.open")
        case "connecting": return localized("state.connecting")
        case "sshUnavailable": return localized("state.sshRetry")
        case "sshDisconnected": return localized("state.sshOff")
        case "sshUnknown": return localized("state.sshMissing")
        case "waiting": return localized("state.waiting")
        case "unavailable": return localized("state.retry")
        case "node": return localized("state.node")
        default: return nil
        }
    }

    var help: String {
        let action = localized("help.action")
        switch state {
        case "noLocal": return localized("help.open") + "\n" + action
        case "connecting": return localized("help.connecting") + "\n" + action
        case "sshUnavailable", "sshDisconnected": return localized("help.sshRetry") + "\n" + action
        case "sshUnknown": return localized("help.sshMissing") + "\n" + action
        case "waiting": return localized("help.waiting") + "\n" + action
        case "unavailable": return localized("help.retry") + "\n" + action
        case "node": return localized("help.node") + "\n" + action
        default: break
        }
        let selection = pinned ? localized("help.pinned") : localized("help.follow")
        let phase = running ? localized("status.running") : localized("status.finished")
        let detail = sessionCoverage.map { localized("help.coverage", $0 * 100) } ?? localized("help.pending")
        let tokens = localized("help.tokens", input.map(String.init) ?? "—", output.map(String.init) ?? "—")
        let cache = localized("help.cache", Self.cachePercent(sessionCached, sessionInput))
        let used = context.map { localized("help.context", $0) } ?? localized("help.contextPending")
        let progress = localized("help.progress", round.map(String.init) ?? "—", sessionSteps.map(String.init) ?? "—")
        return [selection + " · " + phase, progress, localized("help.average", sessionRate) + " · " + detail,
                tokens, cache + " · " + used, action].joined(separator: "\n")
    }
}

final class Strip: NSView {
    var reading = Reading() {
        didSet {
            toolTip = reading.placeholder != nil || (reading.sessionSpeed != nil && Reading.lowCoverage(reading.sessionCoverage)) ? reading.help : nil
            setAccessibilityLabel(reading.help)
            needsDisplay = true
        }
    }
    var selected: Section? { didSet { needsDisplay = true } }
    var selectSection: ((Section?) -> Void)?
    private struct Item {
        let section: Section
        let label: NSAttributedString
        let x: CGFloat
        let hit: NSRect
    }
    private var layoutItems: [Item] {
        let round = reading.round.map(String.init) ?? "—"
        let usage = reading.context.map { MetricTint.formatted($0, decimals: 0, tier: MetricTint.context) + "%" } ?? "—"
        let speedLabel = "\(reading.sessionRate) tok/s"
        let hit = Reading.cachePercent(reading.sessionCached, reading.sessionInput, decimals: 0)
        let total = Reading.count(reading.sessionTotal)
        var labels = [
            localized("strip.round", round) + " · " + speedLabel,
            total + " tok · " + localized("strip.hit", hit),
            reading.compacting == true ? localized("state.compacting") : usage, reading.elapsed
        ]
        // Prefer compact labels before shrinking long numbers.
        var fontSize: CGFloat = 12
        var font = NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .regular)
        func widths() -> [CGFloat] { labels.map { ceil($0.size(withAttributes: [.font: font]).width) } }
        var measured = widths()
        let iconSpace: CGFloat = 19
        let free = bounds.width - 24 - iconSpace * CGFloat(labels.count)
        if measured.reduce(0, +) > free - 21 {
            labels[1] = total + " tok · " + localized("strip.shortHit", hit)
            measured = widths()
        }
        if measured.reduce(0, +) > free - 21 {
            labels[0] = localized("strip.shortRound", round) + " · " + speedLabel
            labels[1] = total + " · " + localized("strip.shortHit", hit)
            measured = widths()
        }
        if measured.reduce(0, +) > free - 21 && reading.compacting == true {
            labels[2] = "…"
            measured = widths()
        }
        while measured.reduce(0, +) > free - 21 && fontSize > 10 {
            fontSize -= 0.5
            font = .monospacedDigitSystemFont(ofSize: fontSize, weight: .regular)
            measured = widths()
        }
        let gap = (free - measured.reduce(0, +)) / CGFloat(labels.count - 1)
        var x: CGFloat = 12
        var items: [Item] = []
        for (index, label) in labels.enumerated() {
            let section = Section.allCases[index]
            let left = index == 0 ? 0 : x - gap / 2
            let right = index == labels.count - 1 ? bounds.width : x + iconSpace + measured[index] + gap / 2
            let hit = NSRect(x: left, y: 0, width: right - left, height: bounds.height)
            let styled = NSMutableAttributedString(string: label, attributes: [
                .font: font, .foregroundColor: NSColor.hudSecondary
            ])
            if section == .session {
                let length = speedLabel.utf16.count
                styled.addAttribute(.foregroundColor, value: reading.sessionTint.color,
                                    range: NSRange(location: styled.length - length, length: length))
            } else if section == .context {
                styled.addAttribute(.foregroundColor, value: MetricTint.context(reading.context).color,
                                    range: NSRange(location: 0, length: styled.length))
            }
            items.append(Item(section: section, label: styled, x: x, hit: hit))
            x += iconSpace + measured[index] + gap
        }
        return items
    }

    private var hovered: Section? { didSet { if hovered != oldValue { needsDisplay = true } } }
    private var tracking: NSTrackingArea?
    private var press: (point: NSPoint, origin: NSPoint)?
    private var dragging = false
    var togglePin: (() -> Void)?
    var resetPosition: (() -> Void)?
    var afterDrag: (() -> Void)?
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.activeAlways, .mouseEnteredAndExited,
            .mouseMoved, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }
    func section(at point: NSPoint) -> Section? {
        guard reading.placeholder == nil else { return nil }
        return layoutItems.first { $0.hit.contains(point) }?.section
    }
    func anchor(_ section: Section) -> CGFloat { layoutItems.first { $0.section == section }?.hit.midX ?? bounds.midX }
    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseMoved(with event: NSEvent) {
        hovered = section(at: convert(event.locationInWindow, from: nil))
    }
    override func mouseExited(with event: NSEvent) { hovered = nil }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { rightMouseDown(with: event); return }
        guard let window, window.isVisible else { return }
        press = (event.locationInWindow, window.frame.origin)
        dragging = false
    }
    override func mouseDragged(with event: NSEvent) {
        guard let press, let window, window.isVisible else { return }
        let point = event.locationInWindow
        if !dragging {
            guard hypot(point.x - press.point.x, point.y - press.point.y) >= 3 else { return }
            dragging = true
            selectSection?(nil)
        }
        let cursor = window.convertPoint(toScreen: point)
        window.setFrameOrigin(NSPoint(x: cursor.x - press.point.x, y: cursor.y - press.point.y))
    }
    override func mouseUp(with event: NSEvent) {
        guard let press else { return }
        self.press = nil
        if dragging {
            dragging = false
            afterDrag?()
        } else {
            let target = section(at: convert(press.point, from: nil))
            selectSection?(target == selected ? nil : target)
        }
    }
    func cancelInteraction() {
        if dragging, let press { window?.setFrameOrigin(press.origin) }
        press = nil
        dragging = false
        hovered = nil
    }
    override func rightMouseDown(with event: NSEvent) {
        selectSection?(nil)
        let menu = NSMenu()
        let pin = menu.addItem(withTitle: reading.pinned ? localized("menu.follow") : localized("menu.pin"),
                               action: #selector(lockThread), keyEquivalent: "")
        pin.target = self
        menu.addItem(withTitle: localized("menu.reset"), action: #selector(reset), keyEquivalent: "").target = self
        menu.addItem(.separator())
        let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Codex Speedline"
        menu.addItem(withTitle: localized("menu.quit", appName), action: #selector(quit), keyEquivalent: "").target = self
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }
    @objc private func lockThread() { togglePin?() }
    @objc private func reset() { resetPosition?() }
    @objc private func quit() { NSApp.terminate(nil) }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    private func icon(_ name: String, at x: CGFloat, color: NSColor) {
        let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .regular)
            .applying(.init(paletteColors: [color]))
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else { return }
        let size = symbol.size
        let rect = NSRect(x: x + (14 - size.width) / 2, y: (bounds.height - size.height) / 2,
                          width: size.width, height: size.height)
        symbol.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    private func contextRing(at x: CGFloat, color: NSColor) {
        let center = NSPoint(x: x + 7, y: bounds.midY)
        let radius: CGFloat = 5.25
        let track = NSBezierPath(ovalIn: NSRect(x: center.x - radius, y: center.y - radius,
                                                 width: radius * 2, height: radius * 2))
        track.lineWidth = 1.7
        NSColor.labelColor.withAlphaComponent(0.20).setStroke()
        track.stroke()
        guard let usage = reading.context, usage > 0 else { return }
        let arc = NSBezierPath()
        arc.appendArc(withCenter: center, radius: radius, startAngle: -90,
                      endAngle: -90 + min(usage, 100) * 3.6, clockwise: false)
        arc.lineWidth = track.lineWidth
        arc.lineCapStyle = .round
        color.setStroke()
        arc.stroke()
    }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8)
        let background = NSColor.controlBackgroundColor.blended(withFraction: 0.15, of: .windowBackgroundColor)
        (background ?? .controlBackgroundColor).withAlphaComponent(0.98).setFill()
        shape.fill()
        NSColor.labelColor.withAlphaComponent(0.10).setStroke()
        shape.lineWidth = 0.5
        shape.stroke()

        let textColor = NSColor.hudSecondary
        if let message = reading.placeholder {
            let style: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 12), .foregroundColor: textColor
            ]
            let size = message.size(withAttributes: style)
            message.draw(at: NSPoint(x: (bounds.midX - size.width / 2).rounded(),
                                     y: (bounds.midY - size.height / 2).rounded()), withAttributes: style)
            return
        }
        for item in layoutItems {
            let section = item.section
            let hit = item.hit
            let x = item.x
            let label = item.label
            if section == selected || section == hovered {
                NSColor.labelColor.withAlphaComponent(section == selected ? 0.085 : 0.045).setFill()
                NSBezierPath(roundedRect: hit.insetBy(dx: 2, dy: 2), xRadius: 6, yRadius: 6).fill()
            }
            if section == .context {
                contextRing(at: x.rounded(), color: MetricTint.context(reading.context).color)
            } else {
                let symbol = section == .timing && reading.pinned ? "pin" : section.symbol
                let tint = section == .session ? reading.sessionTint : .neutral
                icon(symbol, at: x.rounded(), color: tint == .neutral ? .labelColor.withAlphaComponent(0.80) : tint.color)
            }
            let size = label.size()
            let origin = NSPoint(x: (x + 19).rounded(), y: ((bounds.height - size.height) / 2).rounded())
            label.draw(at: origin)
        }
    }
}

final class Controller: NSObject, NSApplicationDelegate {
    let strip = Strip(frame: NSRect(x: 0, y: 0, width: 440, height: 27))
    var panel: NSPanel!
    let detail = DetailView(frame: NSRect(x: 0, y: 0, width: DetailView.cardWidth, height: 1))
    let popover = NSPanel(contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless],
                          backing: .buffered, defer: false)
    var worker: Process?
    var commands: Pipe?
    var clock: Timer?
    var stopping = false
    private var outsideClicks: Any?
    private var localClicks: Any?
    private let workspace = NSWorkspace.shared
    private let codexID = "com.openai.codex"
    private var pendingShow: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel = NSPanel(contentRect: strip.bounds, styleMask: [.nonactivatingPanel, .borderless],
                        backing: .buffered, defer: false)
        panel.title = "Codex Speedline"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = strip
        popover.backgroundColor = .clear
        popover.isOpaque = false
        popover.hidesOnDeactivate = false
        popover.animationBehavior = .none
        popover.hasShadow = true
        popover.acceptsMouseMovedEvents = true
        popover.level = NSWindow.Level(rawValue: panel.level.rawValue + 1)
        popover.collectionBehavior = panel.collectionBehavior
        popover.contentView = detail
        strip.selectSection = { [weak self] in self?.show($0) }
        detail.dismiss = { [weak self] in self?.show(nil) }
        strip.resetPosition = { [weak self] in self?.centerAtTop() }
        strip.afterDrag = { [weak self] in
            self?.fitToScreen()
            self?.panel.saveFrame(usingName: "CodexSpeedlinePosition")
        }
        strip.togglePin = { [weak self] in self?.togglePin() }
        if CommandLine.arguments.count >= 3 && CommandLine.arguments[1] == "--preview" {
            preview(CommandLine.arguments[2])
            return
        }
        let size = strip.bounds.size
        let restored = panel.setFrameUsingName("CodexSpeedlinePosition")
        let center = NSPoint(x: panel.frame.midX, y: panel.frame.midY)
        panel.setFrame(NSRect(x: (center.x - size.width / 2).rounded(), y: (center.y - size.height / 2).rounded(),
                              width: size.width, height: size.height), display: false)
        if restored { fitToScreen() } else { centerAtTop() }
        let events = [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didDeactivateApplicationNotification,
                      NSWorkspace.didHideApplicationNotification,
                      NSWorkspace.didUnhideApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
                      NSWorkspace.activeSpaceDidChangeNotification]
        for event in events {
            workspace.notificationCenter.addObserver(self, selector: #selector(workspaceChanged(_:)),
                                                      name: event, object: nil)
        }
        updateVisibility()
        clock = Timer.scheduledTimer(withTimeInterval: 0.75, repeats: true) { [weak self] _ in
            guard let self else { return }
            // Minimizing the last window may leave Codex as the active application.
            self.updateVisibility()
            if self.panel.isVisible && self.strip.reading.running {
                self.strip.needsDisplay = true
                if self.strip.selected == .timing { self.detail.needsDisplay = true }
            }
        }
        startWorker()
    }

    private func watchOutsideClicks() {
        guard outsideClicks == nil && localClicks == nil else { return }
        let buttons: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        // Codex receives its own clicks because these panels never take focus.
        outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: buttons) { [weak self] _ in
            self?.show(nil)
        }
        localClicks = NSEvent.addLocalMonitorForEvents(matching: buttons) { [weak self] event in
            guard let self else { return event }
            if event.window !== self.popover && event.window !== self.panel { self.show(nil) }
            return event
        }
    }

    private func stopWatchingClicks() {
        if let outsideClicks { NSEvent.removeMonitor(outsideClicks) }
        if let localClicks { NSEvent.removeMonitor(localClicks) }
        outsideClicks = nil
        localClicks = nil
    }

    func show(_ section: Section?) {
        strip.selected = section
        guard let section, panel.isVisible, let screen = panel.screen else {
            stopWatchingClicks()
            popover.orderOut(nil)
            return
        }
        detail.update(strip.reading, section: section)
        let area = screen.visibleFrame.insetBy(dx: 5, dy: 5)
        let bar = panel.frame
        let size = detail.frame.size
        let anchor = bar.minX + strip.anchor(section)
        var x = min(max(area.minX, anchor - size.width / 2), area.maxX - size.width)
        let above = bar.maxY + 6
        let below = bar.minY - size.height - 6
        var y = above + size.height <= area.maxY ? above : max(area.minY, below)
        // A taller stats card may only fit beside a centrally positioned strip.
        if y < bar.maxY && y + size.height > bar.minY {
            let left = bar.minX - size.width - 6
            let right = bar.maxX + 6
            if left >= area.minX || right + size.width <= area.maxX {
                x = left >= area.minX && (anchor <= bar.midX || right + size.width > area.maxX) ? left : right
                y = min(max(area.minY, bar.midY - size.height / 2), area.maxY - size.height)
            }
        }
        popover.setFrame(NSRect(x: x.rounded(), y: y, width: size.width, height: size.height), display: true)
        if !popover.isVisible { popover.orderFrontRegardless() }
        watchOutsideClicks()
    }

    func receive(_ value: Reading) {
        strip.reading = value
        if let section = strip.selected {
            strip.displayIfNeeded()
            show(section)
        }
    }

    private func codexIsVisible() -> Bool {
        guard let app = workspace.frontmostApplication, app.bundleIdentifier == codexID, app.isActive,
              !app.isHidden else { return false }
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        return windows.contains { window in
            window[kCGWindowOwnerPID as String] as? pid_t == app.processIdentifier &&
            window[kCGWindowLayer as String] as? Int == 0
        }
    }

    @objc private func workspaceChanged(_ notification: Notification) {
        let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        // The frontmost app can still be Codex during the deactivation callback.
        if notification.name == NSWorkspace.didDeactivateApplicationNotification {
            if app?.bundleIdentifier == codexID { hideHUD() }
            return
        }
        if notification.name == NSWorkspace.didActivateApplicationNotification, app?.bundleIdentifier != codexID {
            hideHUD()
            return
        }
        updateVisibility()
    }

    private func hideHUD() {
        pendingShow?.invalidate()
        pendingShow = nil
        guard panel.isVisible || popover.isVisible else { return }
        show(nil)
        panel.orderOut(nil)
        strip.cancelInteraction()
        try? commands?.fileHandleForWriting.write(contentsOf: Data("hide\n".utf8))
    }

    private func updateVisibility() {
        guard !stopping else { return }
        guard codexIsVisible() else { hideHUD(); return }
        guard !panel.isVisible, pendingShow == nil else { return }
        // Ignore brief passes through Codex while switching apps or Spaces.
        pendingShow = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.pendingShow = nil
            guard !self.stopping, self.codexIsVisible() else { return }
            self.fitToScreen()
            try? self.commands?.fileHandleForWriting.write(contentsOf: Data("refresh\n".utf8))
            self.panel.orderFrontRegardless()
        }
    }

    func fitToScreen() {
        guard let area = (panel.screen ?? NSScreen.main)?.visibleFrame else { return }
        let frame = panel.frame
        let x = max(area.minX, min(frame.minX, area.maxX - frame.width))
        let y = max(area.minY, min(frame.minY, area.maxY - frame.height))
        let origin = NSPoint(x: x, y: y)
        if origin != frame.origin { panel.setFrameOrigin(origin) }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        updateVisibility()
        return true
    }
    func applicationDidChangeScreenParameters(_ notification: Notification) {
        guard panel?.isVisible == true else { return }
        guard codexIsVisible() else { hideHUD(); return }
        fitToScreen()
        if let section = strip.selected { show(section) }
    }
    func centerAtTop() {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        guard let area = screen?.visibleFrame else { return }
        panel.setFrameTopLeftPoint(NSPoint(x: area.midX - strip.bounds.width / 2, y: area.maxY - 10))
        panel.saveFrame(usingName: "CodexSpeedlinePosition")
    }
    func togglePin() {
        let command = strip.reading.pinned ? "follow\n" : "pin\n"
        try? commands?.fileHandleForWriting.write(contentsOf: Data(command.utf8))
    }

    func startWorker() {
        let resources = Bundle.main.resourceURL!
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let nvm = home + "/.nvm/versions/node"
        let versions = (try? FileManager.default.contentsOfDirectory(atPath: nvm)) ?? []
        let nodes = versions.filter { $0.hasPrefix("v") }.sorted {
            $0.compare($1, options: .numeric) == .orderedDescending
        }.map { nvm + "/" + $0 + "/bin/node" }
        let bundled = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/node")
        let paths = [bundled.path] + nodes + ["/opt/homebrew/bin/node", "/usr/local/bin/node"]
        guard let node = paths.first(where: {
            FileManager.default.isExecutableFile(atPath: $0) && supportsSQLite(at: $0)
        }) else {
            strip.reading = Reading(state: "node")
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
                guard let self, !self.stopping, self.worker == nil else { return }
                self.startWorker()
            }
            return
        }
        let process = Process()
        let output = Pipe()
        let input = Pipe()
        process.executableURL = URL(fileURLWithPath: node)
        process.arguments = ["--no-warnings", resources.appendingPathComponent("metrics.mjs").path]
        if !panel.isVisible { process.arguments?.append("--hidden") }
        var environment = ProcessInfo.processInfo.environment
        environment["HOME"] = home
        process.environment = environment
        process.standardOutput = output
        process.standardInput = input
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async { self?.retry() }
        }
        do {
            try process.run()
        } catch {
            retry()
            return
        }
        worker = process
        commands = input
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var buffer = Data()
            while true {
                let chunk = output.fileHandleForReading.availableData
                if chunk.isEmpty { return }
                buffer.append(chunk)
                while let end = buffer.firstIndex(of: 10) {
                    let row = buffer[..<end]
                    if let value = try? JSONDecoder().decode(Reading.self, from: row) {
                        DispatchQueue.main.async { self?.receive(value) }
                    }
                    buffer.removeSubrange(...end)
                }
            }
        }
    }
    private func supportsSQLite(at path: String) -> Bool {
        let probe = Process()
        probe.executableURL = URL(fileURLWithPath: path)
        probe.arguments = ["--no-warnings", "--input-type=module", "-e",
                           "import { DatabaseSync } from 'node:sqlite'; if (typeof DatabaseSync !== 'function') process.exit(1)"]
        probe.standardInput = FileHandle.nullDevice
        probe.standardOutput = FileHandle.nullDevice
        probe.standardError = FileHandle.nullDevice
        do {
            try probe.run()
            probe.waitUntilExit()
            return probe.terminationStatus == 0
        } catch {
            return false
        }
    }
    func retry() {
        if stopping { return }
        receive(Reading(state: "unavailable"))
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.startWorker() }
    }
    func applicationWillTerminate(_ notification: Notification) {
        stopping = true
        pendingShow?.invalidate()
        clock?.invalidate()
        stopWatchingClicks()
        workspace.notificationCenter.removeObserver(self)
        try? commands?.fileHandleForWriting.close()
        if worker?.isRunning == true { worker?.terminate() }
    }

    func preview(_ path: String) {
        if let mode = ProcessInfo.processInfo.environment["HUD_PREVIEW_APPEARANCE"] {
            panel.appearance = NSAppearance(named: mode == "dark" ? .darkAqua : .aqua)
        }
        let input = FileHandle.standardInput.readDataToEndOfFile()
        guard let value = try? JSONDecoder().decode(Reading.self, from: input) else { exit(1) }
        strip.reading = value
        var view: NSView = strip
        if let number = ProcessInfo.processInfo.environment["HUD_PREVIEW_SECTION"].flatMap(Int.init),
           let section = Section(rawValue: number) {
            popover.appearance = panel.appearance
            detail.update(value, section: section)
            popover.setContentSize(detail.frame.size)
            view = detail
        }
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { exit(1) }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        do { try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path)) }
        catch { exit(1) }
        NSApp.terminate(nil)
    }
}

let app = NSApplication.shared
let controller = Controller()
app.delegate = controller
app.setActivationPolicy(.accessory)
app.run()
