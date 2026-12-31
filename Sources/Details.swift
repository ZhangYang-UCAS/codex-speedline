import AppKit

enum Section: Int, CaseIterable {
    case session, tokens, context, timing

    var title: String {
        switch self {
        case .session: return "会话统计"
        case .tokens: return "本轮 Token 用量"
        case .context: return "上下文窗口"
        case .timing: return "本轮耗时"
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
private func seconds(_ value: Double?) -> String {
    guard let ms = value, ms >= 0 else { return "—" }
    if ms < 1000 { return "\(Int(ms)) 毫秒" }
    if ms < 60000 { return String(format: "%.1f 秒", ms / 1000) }
    return "\(Int(ms / 60000)) 分 \(Int(ms / 1000) % 60) 秒"
}

final class DetailView: NSView {
    static let cardWidth: CGFloat = 324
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
                      size: CGFloat = 12, color: NSColor = .labelColor,
                      bold: Bool = false, trailing: Bool = false) {
        guard !measuring else { return }
        let font = NSFont.monospacedDigitSystemFont(ofSize: size, weight: bold ? .semibold : .regular)
        let style = NSMutableParagraphStyle()
        style.alignment = trailing ? .right : .left
        style.lineBreakMode = .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: style]
        let height = ceil("中文".size(withAttributes: attributes).height)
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
        text(label, x: margin + shift, center: y + 12, width: 165 - shift, color: labelColor)
        text(value, x: right - 135, center: y + 12, width: 135,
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
        text(data.model ?? "等待模型信息", x: margin, center: y + 12, width: inner, size: 11, color: secondary)
        y += 24
        average("平均速度", data.sessionSpeed, data.sessionCoverage, bold: true)
        row("峰值速度", speed(data.peak), tint: .speed(data.peak))
        row("最近速度", speed(data.recent), tint: .speed(data.recent))
        if trend.isHidden {
            text("等待首次有效测速", x: margin, center: y + 15, width: inner, size: 11, color: secondary)
            y += 30
        } else {
            if measuring {
                // A borderless panel can still have zero width during its first measurement.
                trend.frame = NSRect(x: margin, y: y + 5, width: Self.cardWidth - 2 * margin, height: SpeedChart.height)
            }
            y += SpeedChart.height + 10
        }
        average("本轮均速 · \(number(data.steps)) 步", data.speed, data.coverage)
        row("会话缓存命中", Reading.cachePercent(data.sessionCached, data.sessionInput))
        divider()
        row("会话已测 / 总步数", "\(number(data.sessionMeasured)) / \(number(data.sessionSteps))")
        row("会话 / 本轮输出覆盖率", percent(data.sessionCoverage.map { $0 * 100 }) + " / " + percent(data.coverage.map { $0 * 100 }))
        if (data.sessionSpeed != nil && Reading.lowCoverage(data.sessionCoverage)) ||
           (data.speed != nil && Reading.lowCoverage(data.coverage)) {
            text("≈ 表示可测速的输出不足一半", x: margin, center: y + 10, width: inner, size: 11, color: secondary)
            y += 20
        }
        row("会话累计 Token", number(data.sessionTotal), emphasized: true)
        if let n = data.agents, n > 0 {
            row("直属子智能体 · \(n) 个", number(data.agentTokens) + " tok")
        }
    }

    private func tokens() {
        row("本轮缓存命中", Reading.cachePercent(data.cached, data.input), emphasized: true)
        let miss = data.input.flatMap { input in data.cached.map { input - $0 } }
        let writes = data.writes.flatMap { value in value <= (miss ?? -1) ? value : nil }
        let uncached = miss.map { $0 - (writes ?? 0) }
        bar([(data.cached, .systemBlue), (writes, .systemTeal), (uncached, .systemOrange),
             (data.output, .systemPurple)], total: data.total)
        row("缓存读取", number(data.cached) + " tok", dot: .systemBlue)
        row("缓存写入", number(writes) + " tok", dot: .systemTeal)
        row(writes == nil ? "未命中输入" : "未缓存输入", number(uncached) + " tok", dot: .systemOrange)
        row("输出", number(data.output) + " tok", dot: .systemPurple)
        divider()
        row("其中推理输出", number(data.reasoning) + " tok")
        row("输入合计", number(data.input) + " tok")
        divider()
        row("会话累计", number(data.sessionTotal) + " tok", emphasized: true)
        row("会话缓存命中", Reading.cachePercent(data.sessionCached, data.sessionInput))
        row("会话累计输入", number(data.sessionInput) + " tok")
        row("会话缓存读取", number(data.sessionCached) + " tok")
        let output = data.sessionTotal.flatMap { total in data.sessionInput.map { total - $0 } }
        row("会话累计输出", number(output) + " tok")
    }

    private func context() {
        if data.compacting == true {
            text("上下文已压缩，等待下一次用量更新", x: margin, center: y + 16,
                 width: inner, color: secondary)
            y += 32
            return
        }
        let tint = MetricTint.context(data.context)
        let alert = tint == .neutral ? nil : tint
        let usedPercent = data.context.map { MetricTint.formatted($0, decimals: 1, tier: MetricTint.context) + "%" } ?? "—"
        row("已用 " + usedPercent, number(data.used) + " tok", emphasized: true,
            tint: alert, labelColor: tint.color)
        let fresh = data.contextInput.flatMap { count in data.contextRead.map { count - $0 } }
        let remaining = data.capacity.flatMap { cap in data.used.map { max(0, cap - $0) } }
        let read = data.contextRead ?? data.contextInput
        let segments: [(Int?, NSColor)] = [(read, .systemBlue), (fresh, .systemOrange), (data.contextOutput, .systemPurple)]
        bar(segments, total: data.capacity)
        row(data.contextRead == nil ? "输入" : "缓存复用", number(read) + " tok", dot: .systemBlue)
        if data.contextRead != nil { row("新增输入", number(fresh) + " tok", dot: .systemOrange) }
        row("模型输出", number(data.contextOutput) + " tok", dot: .systemPurple)
        row("剩余空间", number(remaining) + " tok", dot: .systemGray, tint: alert)
        divider()
        row("最近一次输入", number(data.contextInput) + " tok")
        if let input = data.contextInput, input > 0, let cache = data.contextRead {
            bar([(cache, .systemBlue), (fresh, .systemOrange)], total: input)
            row("输入复用率", Reading.cachePercent(cache, input), emphasized: true)
        }
    }

    private func timing() {
        row("模型及等待（估算）", seconds(data.modelAndWaitMs))
        row("其中已测生成用时", seconds(data.modelMs))
        row("本轮首 Token 延迟", data.running && data.ttft == nil ? "本轮结束后更新" : seconds(data.ttft))
        row("已测 / 本轮步数", "\(number(data.measured)) / \(number(data.steps))")
        row("本轮输出覆盖率", percent(data.coverage.map { $0 * 100 }))
        divider()
        row("工具实际占时", seconds(data.toolMs))
        row("工具累计 · \(data.toolCount ?? 0) 次", seconds(data.toolSumMs))
        text("实际占时合并了并行工具的重叠时段", x: margin, center: y + 11, width: inner,
             size: 11, color: secondary)
        y += 21
        divider()
        row("会话已测生成用时", seconds(data.sessionDecodeMs))
        if let count = data.ttftCount, count > 0 {
            row("\(count) 轮平均首 Token 延迟", seconds(data.averageTTFT))
        }
        row("状态", data.running ? "进行中" : (data.state == "aborted" ? "已中止" : "已结束"))
    }

    private func layoutCard() {
        y = 12
        let name = data.name.flatMap { $0.isEmpty ? nil : $0 } ?? "当前对话"
        text((data.pinned ? "已锁定 · " : "") + name, x: margin, center: y + 9, width: inner - 24,
             size: 11, color: secondary)
        text("×", x: right - 9, center: y + 8, width: 16, size: 16, color: secondary)
        y += 24
        if !measuring {
            let symbol = NSImage(systemSymbolName: section.symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
                    .applying(.init(paletteColors: [NSColor.labelColor])))
            symbol?.draw(in: NSRect(x: margin, y: y + 5, width: 15, height: 15), from: .zero,
                         operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        let value: String
        switch section {
        case .session: value = "\(number(data.round)) 轮 \(number(data.sessionSteps)) 步"
        case .tokens: value = number(data.total) + " tok"
        case .context: value = number(data.capacity) + " tok"
        case .timing: value = data.elapsed
        }
        text(section.title, x: margin + 22, center: y + 12, width: 143, size: 13, bold: true)
        text(value, x: right - 148, center: y + 12, width: 148, size: 13, bold: true, trailing: true)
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
