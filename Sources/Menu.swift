import AppKit

enum UsageMenu {
    static func populate(_ menu: NSMenu, results: [Provider: [Meter]], logos: [NSImage]) {

        menu.removeAllItems()
        for (provider, logo) in zip(Provider.allCases, logos) {
            menu.addItem(header(provider, logo))
            let meters = results[provider] ?? []
            if meters.isEmpty {
                let message = results[provider] == nil ? "Loading…" : "Usage unavailable"
                menu.addItem(withTitle: message, action: nil, keyEquivalent: "").isEnabled = false
            }
            for meter in meters {
                let row = NSMenuItem()
                row.view = MeterView(meter)
                menu.addItem(row)
            }
            menu.addItem(.separator())
        }
        menu.addItem(
            withTitle: "Quit UsageBar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"
        ).target = NSApp
    }

    private static func header(_ provider: Provider, _ logo: NSImage) -> NSMenuItem {
        let header = NSMenuItem()
        let view = ProviderHeaderView(frame: NSRect(x: 0, y: 0, width: 300, height: 26))
        view.openUsage = { NSWorkspace.shared.open(provider.usageURL) }
        view.toolTip = "Open usage page"
        let icon = NSImageView(image: logo)
        icon.frame = NSRect(x: 14, y: 5, width: 16, height: 16)
        icon.contentTintColor = .labelColor
        view.addSubview(icon)
        let name = NSTextField(labelWithString: provider.name)
        name.font = .systemFont(ofSize: 13, weight: .semibold)
        name.frame = NSRect(x: 35, y: 4, width: 240, height: 18)
        view.addSubview(name)
        header.view = view
        return header
    }

    static func weeklyImage(_ values: [String], logos: [NSImage]) -> NSImage {
        let labels = values.map {
            NSAttributedString(
                string: $0,
                attributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
                    .foregroundColor: NSColor.black,
                ])
        }
        let width =
            labels.reduce(CGFloat(0)) { $0 + 19 + ceil($1.size().width) } + CGFloat(labels.count - 1) * 10
        let image = NSImage(size: NSSize(width: width, height: 18), flipped: false) { _ in
            var x: CGFloat = 0
            for (logo, label) in zip(logos, labels) {
                logo.draw(in: NSRect(x: x, y: 1, width: 16, height: 16))
                label.draw(at: NSPoint(x: x + 19, y: floor((18 - label.size().height) / 2)))
                x += 29 + ceil(label.size().width)
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

final class ProviderHeaderView: NSView {
    var openUsage: (() -> Void)?

    override func mouseDown(with event: NSEvent) {
        openUsage?()
        enclosingMenuItem?.menu?.cancelTracking()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }
}

final class MeterView: NSView {
    let meter: Meter
    private let countdown = NSTextField(labelWithString: "")

    init(_ meter: Meter) {
        self.meter = meter
        super.init(frame: NSRect(x: 0, y: 0, width: 300, height: 38))
        let label = NSTextField(labelWithString: meter.percent)
        label.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        label.alignment = .right
        label.frame = NSRect(x: 228, y: 14, width: 60, height: 19)
        countdown.frame = NSRect(x: 12, y: 14, width: 216, height: 19)
        addSubview(countdown)
        addSubview(label)
        update()
    }

    required init?(coder: NSCoder) { nil }

    func update() {
        let text = NSMutableAttributedString(
            string: meter.title + " ",
            attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            ])
        text.append(
            NSAttributedString(
                string: meter.countdown,
                attributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular),
                    .foregroundColor: NSColor.secondaryLabelColor,
                ]))
        countdown.attributedStringValue = text
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let track = NSRect(x: 14, y: 6, width: 272, height: 5)
        let path = NSBezierPath(roundedRect: track, xRadius: 2.5, yRadius: 2.5)
        NSColor.labelColor.withAlphaComponent(0.12).setFill()
        path.fill()
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        var fill = track
        fill.size.width *= max(0, min(1, meter.used / 100))
        switch meter.used {
        case 100...: NSColor(srgbRed: 0.75, green: 0.29, blue: 0.27, alpha: 1).setFill()
        case 90...: NSColor(srgbRed: 0.79, green: 0.51, blue: 0.22, alpha: 1).setFill()
        default: NSColor.controlAccentColor.setFill()
        }
        fill.fill()
        NSGraphicsContext.restoreGraphicsState()

        if let elapsed = meter.elapsedFraction(at: Date()) {
            let x = track.minX + (elapsed * track.width).rounded()
            let marker = NSRect(x: x - 1, y: track.minY - 2, width: 2, height: track.height + 4)
            NSColor.labelColor.withAlphaComponent(0.8).setFill()
            NSBezierPath(roundedRect: marker, xRadius: 1, yRadius: 1).fill()
        }
    }
}
