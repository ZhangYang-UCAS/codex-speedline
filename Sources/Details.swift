import AppKit

enum Section: Int, CaseIterable {
    case session, tokens, context, timing

    var title: String {
        switch self {
        case .session: return localized("session.title")
        case .tokens: return localized("tokens.title")
        case .context: return localized("context.title")
        case .timing: return localized("timing.title")
        }
    }

    var symbol: String {
        switch self {
        case .session: return "speedometer"
        case .tokens: return "cylinder.split.1x2"
        case .context: return "circle.circle"
        case .timing: return "clock"
        }
    }
}

private func number(_ count: Int?) -> String {
    count?.formatted(.number.locale(Locale(identifier: "en_US"))) ?? "—"
}
private func percent(_ value: Double?) -> String {
    value.map { String(format: "%.1f%%", $0) } ?? "—"
}
private func speed(_ value: Double?) -> String {
    value.map { MetricTint.formatted($0, decimals: 1, tier: MetricTint.speed) + " tok/s" } ?? "—"
}
private func referenceCost(_ value: Double?) -> String {
    guard let value, value.isFinite, value >= 0 else { return "—" }
    if value > 0 && value < 0.01 { return "< $0.01" }
    return String(format: "≈ $%.2f", value)
}

private func seconds(_ value: Double?) -> String {
    guard let ms = value, ms >= 0 else { return "—" }
    if ms < 1000 { return localized("time.ms", Int(ms)) }
    if ms < 60000 { return localized("time.seconds", ms / 1000) }
    return localized("time.minutes", Int(ms / 60000), Int(ms / 1000) % 60)
}

final class DetailView: NSView {
    static let cardWidth: CGFloat = 344
    private let trend = SpeedChart(frame: .zero)
    private var section = Section.session
    private var data = Reading()
    var dismiss: (() -> Void)?
    private var y: CGFloat = 0
    private var measuring = false
    private let margin: CGFloat = 16
    private var right: CGFloat { bounds.width - margin }
    private var inner: CGFloat { right - margin }
    private var secondary: NSColor { .hudSecondary }
    private let gray = NSColor.labelColor.withAlphaComponent(0.08)
    private var closeRect: NSRect { NSRect(x: right - 16, y: 8, width: 26, height: 26) }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        if closeRect.contains(convert(event.locationInWindow, from: nil)) { dismiss?() }
    }
    override func resetCursorRects() { addCursorRect(closeRect, cursor: .pointingHand) }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    func update(_ reading: Reading, section: Section) {
        data = reading
        self.section = section
        if trend.superview == nil { addSubview(trend) }
        trend.update(section == .session && reading.placeholder == nil ? reading.samples ?? [] : [])
        measuring = true
        layoutCard()
        measuring = false
        setFrameSize(NSSize(width: Self.cardWidth, height: y))
        needsDisplay = true
    }

    private func text(_ value: String, x: CGFloat, center: CGFloat, width: CGFloat,
                      size: CGFloat = 12.5, color: NSColor = .labelColor,
                      bold: Bool = false, trailing: Bool = false) {
        guard !measuring else { return }
        let font = NSFont.monospacedDigitSystemFont(ofSize: size, weight: bold ? .semibold : .regular)
        let style = NSMutableParagraphStyle()
        style.alignment = trailing ? .right : .left
        style.lineBreakMode = .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: style]
        let height = ceil(value.size(withAttributes: attributes).height)
        value.draw(in: NSRect(x: x, y: (center - height / 2).rounded(), width: width, height: height + 2),
                   withAttributes: attributes)
    }

    private func divider() {
        y += 6
        if !measuring {
            NSColor.separatorColor.setFill()
            NSRect(x: margin, y: y, width: inner, height: 0.5).fill()
        }
        y += 7
    }

    private func row(_ label: String, _ value: String, dot: NSColor? = nil, emphasized: Bool = false,
                     tint: MetricTint? = nil, labelColor: NSColor = .hudSecondary) {
        let shift: CGFloat = dot == nil ? 0 : 14
        if !measuring, let dot {
            dot.setFill()
            NSBezierPath(roundedRect: NSRect(x: margin, y: y + 8, width: 8, height: 8),
                         xRadius: 2, yRadius: 2).fill()
        }
        text(label, x: margin + shift, center: y + 12, width: inner - 153 - shift, color: labelColor)
        text(value, x: right - 145, center: y + 12, width: 145,
             color: tint?.color ?? .labelColor, bold: emphasized, trailing: true)
        y += 24
    }

    private func bar(_ segments: [(Int?, NSColor)], total: Int?) {
        defer { y += 18 }
        guard !measuring, let total, total > 0 else { return }
        let rect = NSRect(x: margin, y: y + 5, width: inner, height: 7)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: rect, xRadius: 3.5, yRadius: 3.5).addClip()
        gray.setFill()
        rect.fill()
        var x = margin
        for (count, color) in segments {
            guard let count, count > 0 else { continue }
            let width = inner * CGFloat(count) / CGFloat(total)
            color.setFill()
            NSRect(x: x, y: rect.minY, width: width, height: rect.height).fill()
            x += width
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    private func average(_ label: String, _ rate: Double?, _ share: Double?, bold: Bool = false) {
        let partial = rate != nil && Reading.lowCoverage(share)
        let value = (partial ? "≈ " : "") + speed(rate)
        row(label, value, emphasized: bold, tint: partial ? .neutral : .speed(rate))
    }

    private func session() {
        text(data.model ?? localized("session.model"), x: margin, center: y + 12, width: inner, size: 11.5, color: secondary)
        y += 24
        average(localized("session.average"), data.sessionSpeed, data.sessionCoverage, bold: true)
        row(localized("session.peak"), speed(data.peak), tint: .speed(data.peak))
        row(localized("session.recent"), speed(data.recent), tint: .speed(data.recent))
        if trend.isHidden {
            text(localized("session.waiting"), x: margin, center: y + 15, width: inner, size: 11.5, color: secondary)
            y += 30
        } else {
            if measuring {
                // A borderless panel can still have zero width during its first measurement.
                trend.frame = NSRect(x: margin, y: y + 5, width: Self.cardWidth - 2 * margin, height: SpeedChart.height)
            }
            y += SpeedChart.height + 10
        }
        let turnLabel = data.steps == 1 ? localized("session.singleStep") : localized("session.turn", number(data.steps))
        average(turnLabel, data.speed, data.coverage)
        row(localized("session.hit"), Reading.cachePercent(data.sessionCached, data.sessionInput))
        divider()
        row(localized("session.measured"), "\(number(data.sessionMeasured)) / \(number(data.sessionSteps))")
        row(localized("session.coverage"), percent(data.sessionCoverage.map { $0 * 100 }) + " / " + percent(data.coverage.map { $0 * 100 }))
        if (data.sessionSpeed != nil && Reading.lowCoverage(data.sessionCoverage)) ||
           (data.speed != nil && Reading.lowCoverage(data.coverage)) {
            text(localized("session.approx"), x: margin, center: y + 10, width: inner, size: 11.5, color: secondary)
            y += 20
        }
        row(localized("session.total"), number(data.sessionTotal), emphasized: true)
        row(localized("session.cost"), referenceCost(data.sessionCostUSD), emphasized: true)
        if let n = data.agents, n > 0 {
            row(localized("session.agents", n), number(data.agentTokens) + " tok")
        }
    }

    private func tokens() {
        row(localized("tokens.hit"), Reading.cachePercent(data.cached, data.input), emphasized: true)
        let miss = data.input.flatMap { input in data.cached.map { input - $0 } }
        let writes = data.writes.flatMap { value in value <= (miss ?? -1) ? value : nil }
        let uncached = miss.map { $0 - (writes ?? 0) }
        bar([(data.cached, .systemBlue), (writes, .systemTeal), (uncached, .systemOrange),
             (data.output, .systemPurple)], total: data.total)
        row(localized("tokens.read"), number(data.cached) + " tok", dot: .systemBlue)
        row(localized("tokens.writes"), number(writes) + " tok", dot: .systemTeal)
        row(writes == nil ? localized("tokens.missed") : localized("tokens.uncached"), number(uncached) + " tok", dot: .systemOrange)
        row(localized("tokens.output"), number(data.output) + " tok", dot: .systemPurple)
        divider()
        row(localized("tokens.reasoning"), number(data.reasoning) + " tok")
        row(localized("tokens.input"), number(data.input) + " tok")
        divider()
        row(localized("tokens.total"), number(data.sessionTotal) + " tok", emphasized: true)
        row(localized("session.hit"), Reading.cachePercent(data.sessionCached, data.sessionInput))
        row(localized("tokens.sessionInput"), number(data.sessionInput) + " tok")
        row(localized("tokens.sessionRead"), number(data.sessionCached) + " tok")
        let output = data.sessionTotal.flatMap { total in data.sessionInput.map { total - $0 } }
        row(localized("tokens.sessionOutput"), number(output) + " tok")
    }

    private func context() {
        if data.compacting == true {
            text(localized("context.waiting"), x: margin, center: y + 16,
                 width: inner, color: secondary)
            y += 32
            return
        }
        let tint = MetricTint.context(data.context)
        let alert = tint == .neutral ? nil : tint
        let usedPercent = data.context.map { MetricTint.formatted($0, decimals: 1, tier: MetricTint.context) + "%" } ?? "—"
        row(localized("context.used", usedPercent), number(data.used) + " tok", emphasized: true,
            tint: alert, labelColor: tint.color)
        let fresh = data.contextInput.flatMap { count in data.contextRead.map { count - $0 } }
        let remaining = data.capacity.flatMap { cap in data.used.map { max(0, cap - $0) } }
        let read = data.contextRead ?? data.contextInput
        let segments: [(Int?, NSColor)] = [(read, .systemBlue), (fresh, .systemOrange), (data.contextOutput, .systemPurple)]
        bar(segments, total: data.capacity)
        row(data.contextRead == nil ? localized("context.input") : localized("context.reused"), number(read) + " tok", dot: .systemBlue)
        if data.contextRead != nil { row(localized("context.fresh"), number(fresh) + " tok", dot: .systemOrange) }
        row(localized("context.output"), number(data.contextOutput) + " tok", dot: .systemPurple)
        row(localized("context.remaining"), number(remaining) + " tok", dot: .systemGray, tint: alert)
        divider()
        row(localized("context.last"), number(data.contextInput) + " tok")
        if let input = data.contextInput, input > 0, let cache = data.contextRead {
            bar([(cache, .systemBlue), (fresh, .systemOrange)], total: input)
            row(localized("context.reuse"), Reading.cachePercent(cache, input), emphasized: true)
        }
    }

    private func timing() {
        row(localized("timing.estimate"), seconds(data.modelAndWaitMs))
        row(localized("timing.decode"), seconds(data.modelMs))
        row(localized("timing.first"), data.running && data.ttft == nil ? localized("timing.pending") : seconds(data.ttft))
        row(localized("timing.measured"), "\(number(data.measured)) / \(number(data.steps))")
        row(localized("timing.coverage"), percent(data.coverage.map { $0 * 100 }))
        divider()
        row(localized("timing.tools"), seconds(data.toolMs))
        let calls = data.toolCount ?? 0
        row(calls == 1 ? localized("timing.singleCall") : localized("timing.sum", calls), seconds(data.toolSumMs))
        text(localized("timing.parallel"), x: margin, center: y + 11, width: inner,
             size: 11.5, color: secondary)
        y += 21
        divider()
        row(localized("timing.session"), seconds(data.sessionDecodeMs))
        if let count = data.ttftCount, count > 0 {
            row(count == 1 ? localized("timing.singleTurn") : localized("timing.avg", count), seconds(data.averageTTFT))
        }
        row(localized("timing.status"), data.running ? localized("status.running") : (data.state == "aborted" ? localized("status.aborted") : localized("status.finished")))
    }

    private func layoutCard() {
        y = 12
        let name = data.name.flatMap { $0.isEmpty ? nil : $0 } ?? localized("card.current")
        text(data.pinned ? localized("card.pinned", name) : name, x: margin, center: y + 9, width: inner - 24,
             size: 11.5, color: secondary)
        text("×", x: right - 9, center: y + 8, width: 16, size: 16, color: secondary)
        y += 24
        if !measuring {
            let symbol = NSImage(systemSymbolName: section.symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 13.5, weight: .medium)
                    .applying(.init(paletteColors: [NSColor.labelColor])))
            symbol?.draw(in: NSRect(x: margin, y: y + 5, width: 15, height: 15), from: .zero,
                         operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        let value: String
        switch section {
        case .session: value = localized("strip.progress", number(data.round), number(data.sessionSteps))
        case .tokens: value = number(data.total) + " tok"
        case .context: value = number(data.capacity) + " tok"
        case .timing: value = data.elapsed
        }
        text(section.title, x: margin + 22, center: y + 12, width: 112, size: 13.5, bold: true)
        text(value, x: right - 174, center: y + 12, width: 174, size: 13.5, bold: true, trailing: true)
        y += 25
        divider()
        if let placeholder = data.placeholder {
            text(placeholder, x: margin, center: y + 13, width: inner, color: secondary)
            y += 26
        } else {
            switch section {
            case .session: session()
            case .tokens: tokens()
            case .context: context()
            case .timing: timing()
            }
        }
        y += 12
    }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 13, yRadius: 13)
        NSColor.controlBackgroundColor.setFill()
        shape.fill()
        NSColor.separatorColor.setStroke()
        shape.lineWidth = 0.5
        shape.stroke()
        layoutCard()
    }
}
