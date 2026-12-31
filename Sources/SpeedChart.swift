import AppKit

struct SpeedSample: Decodable {
    let step: Int?
    let settledAt: Double?
    let speed: Double?
    let hit: Double?
    let output: Int?
    let durationMs: Double?
}

final class SpeedChart: NSView {
    static let height: CGFloat = 160
    private static let clock: DateFormatter = {
        let clock = DateFormatter()
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.timeZone = .autoupdatingCurrent
        clock.dateFormat = "HH:mm:ss"
        return clock
    }()

    private var samples: [SpeedSample] = []
    private var hover: Int? {
        didSet { if hover != oldValue { needsDisplay = true } }
    }
    private var plot: NSRect { NSRect(x: 15, y: 36, width: bounds.width - 30, height: 64) }
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func update(_ values: [SpeedSample]) {
        let measured = values.filter { ($0.speed ?? 0) > 0 }
        if let hover, window?.isVisible != true || !measured.indices.contains(hover) ||
            measured[hover].settledAt != samples[hover].settledAt {
            self.hover = nil
        }
        samples = measured
        isHidden = measured.isEmpty
        needsDisplay = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil, trackingAreas.isEmpty else { return }
        // The chart is attached before the panel is sized. AppKit follows its visible rect.
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeAlways,
            .mouseEnteredAndExited, .mouseMoved], owner: self))
    }

    override func resetCursorRects() {
        addCursorRect(plot.insetBy(dx: -6, dy: -6), cursor: .crosshair)
    }

    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseExited(with event: NSEvent) { hover = nil }
    override func mouseDown(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseDragged(with event: NSEvent) { mouseMoved(with: event) }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard samples.count > 1, plot.width > 0, plot.insetBy(dx: -6, dy: -6).contains(point) else {
            hover = nil
            return
        }
        let fraction = min(1, max(0, (point.x - plot.minX) / plot.width))
        hover = Int((fraction * CGFloat(samples.count - 1)).rounded())
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    private func caption(_ value: String, x: CGFloat, y: CGFloat, width: CGFloat,
                         color: NSColor = .hudSecondary, bold: Bool = false, trailing: Bool = false) {
        let style = NSMutableParagraphStyle()
        style.alignment = trailing ? .right : .left
        style.lineBreakMode = .byTruncatingTail
        let font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: bold ? .semibold : .regular)
        value.draw(in: NSRect(x: x, y: y - 8, width: width, height: 18),
                   withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
    }

    private func x(_ index: Int) -> CGFloat {
        samples.count == 1 ? plot.midX : plot.minX + plot.width * CGFloat(index) / CGFloat(samples.count - 1)
    }

    private func point(_ index: Int, _ value: Double, scale: Double) -> NSPoint {
        NSPoint(x: x(index), y: plot.maxY - plot.height * min(1, max(0, value / scale)))
    }

    private func series(_ key: KeyPath<SpeedSample, Double?>, scale: Double,
                        color: NSColor, shaded: Bool = false) {
        let path = NSBezierPath()
        var previous: NSPoint?
        for (i, sample) in samples.enumerated() {
            guard let value = sample[keyPath: key] else {
                previous = nil
                continue
            }
            let next = point(i, value, scale: scale)
            if let previous {
                // Horizontal tangents keep the curve between the two real values.
                let mid = (previous.x + next.x) / 2
                path.curve(to: next, controlPoint1: NSPoint(x: mid, y: previous.y),
                           controlPoint2: NSPoint(x: mid, y: next.y))
            } else {
                path.move(to: next)
                if i + 1 == samples.count || samples[i + 1][keyPath: key] == nil {
                    color.setFill()
                    NSBezierPath(ovalIn: NSRect(x: next.x - 1.6, y: next.y - 1.6, width: 3.2, height: 3.2)).fill()
                }
            }
            previous = next
        }
        if shaded && samples.count > 1 {
            let area = NSBezierPath()
            area.append(path)
            area.line(to: NSPoint(x: plot.maxX, y: plot.maxY))
            area.line(to: NSPoint(x: plot.minX, y: plot.maxY))
            area.close()
            NSGraphicsContext.saveGraphicsState()
            area.addClip()
            let gradient = NSGradient(starting: color.withAlphaComponent(0.19), ending: color.withAlphaComponent(0.01))
            gradient?.draw(from: NSPoint(x: plot.minX, y: plot.minY),
                           to: NSPoint(x: plot.minX, y: plot.maxY), options: [])
            NSGraphicsContext.restoreGraphicsState()
        }
        color.setStroke()
        path.lineWidth = shaded ? 1.8 : 1.5
        path.lineCapStyle = .round
        path.stroke()
    }

    private func marker(_ center: NSPoint, color: NSColor, radius: CGFloat) {
        let circle = NSBezierPath(ovalIn: NSRect(x: center.x - radius, y: center.y - radius,
                                                width: 2 * radius, height: 2 * radius))
        NSColor.controlBackgroundColor.setFill()
        circle.fill()
        color.setStroke()
        circle.lineWidth = 1.7
        circle.stroke()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard !samples.isEmpty, plot.width > 0 else { return }
        let index = hover ?? samples.count - 1
        let sample = samples[index]
        guard let rate = sample.speed else { return }
        let blue = NSColor.systemBlue.hudAccent(shade: 0.23, lift: 0.20)
        let green = NSColor.systemGreen.hudAccent(shade: 0.42, lift: 0.17)
        let background = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 9, yRadius: 9)
        NSColor.labelColor.withAlphaComponent(0.03).setFill()
        background.fill()
        NSColor.labelColor.withAlphaComponent(0.10).setStroke()
        background.lineWidth = 0.7
        background.stroke()
        let time = sample.settledAt.map { Self.clock.string(from: Date(timeIntervalSince1970: $0 / 1000)) }
        caption(sample.step.map { localized("chart.step", $0) } ?? "—", x: 11, y: 16, width: 84, color: .labelColor, bold: true)
        let countLabel = samples.count == 1 ? localized("chart.sample") : localized("chart.samples", samples.count)
        caption(countLabel, x: 95, y: 16, width: bounds.width - 170)
        caption(time ?? "—", x: bounds.width - 77, y: 16, width: 66, trailing: true)

        let peak = samples.compactMap(\.speed).max() ?? 1
        let scale = max(10, ceil(peak / 10) * 10)
        series(\.speed, scale: scale, color: blue, shaded: true)
        series(\.hit, scale: 100, color: green)
        let focus = point(index, rate, scale: scale)
        let guides = NSBezierPath()
        guides.move(to: NSPoint(x: focus.x, y: plot.minY - 5))
        guides.line(to: NSPoint(x: focus.x, y: plot.maxY + 3))
        guides.move(to: NSPoint(x: plot.minX, y: focus.y))
        guides.line(to: NSPoint(x: plot.maxX, y: focus.y))
        guides.setLineDash([3, 3], count: 2, phase: 0)
        guides.lineWidth = 0.8
        NSColor.labelColor.withAlphaComponent(0.38).setStroke()
        guides.stroke()
        marker(focus, color: blue, radius: 4)
        if let hit = sample.hit {
            marker(point(index, hit, scale: 100), color: green, radius: 3)
        }

        let hitLabel = sample.hit.map { value in
            value < 100 && value >= 99.95 ? "<100%" : String(format: "%.1f%%", value)
        } ?? "—"
        caption(localized("chart.speed"), x: 11, y: 117, width: 40)
        caption(String(format: "%.1f tok/s", rate), x: 53, y: 117, width: 111, color: blue, bold: true)
        caption(localized("chart.hit"), x: bounds.width - 134, y: 117, width: 64)
        caption(hitLabel, x: bounds.width - 72, y: 117, width: 61, color: green, bold: true, trailing: true)
        NSColor.separatorColor.setFill()
        NSRect(x: 11, y: 130, width: bounds.width - 22, height: 0.5).fill()
        let output = sample.output.map { $0.formatted(.number.locale(Locale(identifier: "en_US"))) } ?? "—"
        let duration = sample.durationMs.map { localized("chart.duration", $0 / 1000) } ?? "—"
        caption(localized("chart.output", output), x: 11, y: 145, width: 145)
        caption(duration, x: bounds.width - 161, y: 145, width: 150, trailing: true)
    }
}
