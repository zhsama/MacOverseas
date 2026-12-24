import AppKit
import QuartzCore

/// Draws an SF Symbol tinted cleanly with `color` while preserving transparent inner cutouts on `.fill` multi-layer symbols
/// (unlike `.init(paletteColors: [color])`, which paints both primary and secondary layers identically into a solid blob).
private func drawTintedMonochromeSymbol(_ symbol: NSImage, in rect: NSRect, color: NSColor, flipped: Bool) {
    let mono = symbol.withSymbolConfiguration(.preferringMonochrome()) ?? symbol
    let size = rect.size
    guard size.width > 0, size.height > 0 else { return }
    let tinted = NSImage(size: size, flipped: flipped) { bounds in
        mono.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: flipped, hints: nil)
        color.setFill()
        bounds.fill(using: .sourceAtop)
        return true
    }
    tinted.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: flipped, hints: nil)
}

extension ScenarioID {
    var launchIcon: NSImage {
        let path: String
        let tint: NSColor
        switch self {
        case .appleIntelligence: (path, tint) = ("/System/Applications/Siri.app", .systemIndigo)
        case .chatgptExtension: (path, tint) = ("/Applications/ChatGPT.app", .systemTeal)
        case .appleNews: (path, tint) = ("/System/Applications/News.app", .systemRed)
        case .intlMaps: (path, tint) = ("/System/Applications/Maps.app", .systemGreen)
        case .spotlightWeather: (path, tint) = ("/System/Applications/Weather.app", .systemBlue)
        case .privateRelay: (path, tint) = ("/System/Library/CoreServices/iCloud.app", .systemCyan)
        case .mediaSuite: (path, tint) = ("/System/Applications/TV.app", .darkGray)
        case .devAndSafety: (path, tint) = ("/System/Applications/Time Machine.app", .systemMint)
        }
        if self == .privateRelay, let bundled = NSImage(contentsOfFile: path + "/Contents/Resources/AppIcon.icns") {
            return bundled
        }
        if FileManager.default.fileExists(atPath: path) {
            return NSWorkspace.shared.icon(forFile: path)
        }
        let glyph = NSImage(systemSymbolName: sfSymbol, accessibilityDescription: nil)
        return NSImage(size: NSSize(width: 68, height: 68), flipped: false) { _ in
            tint.setFill()
            NSBezierPath(roundedRect: NSRect(x: 6, y: 6, width: 56, height: 56), xRadius: 13, yRadius: 13).fill()
            if let glyph {
                drawTintedMonochromeSymbol(glyph, in: NSRect(x: 18, y: 18, width: 32, height: 32), color: .white, flipped: false)
            }
            return true
        }
    }
}

extension LaunchpadTileID {
    var launchIcon: NSImage {
        if let scenario { return scenario.launchIcon }
        if let bundled = FeedbackAssetLoader.bundledImage(named: "icon-multi-ai-bridge", ext: "png") {
            return bundled
        }
        let glyph = NSImage(systemSymbolName: "bolt.shield.fill", accessibilityDescription: nil)
        return NSImage(size: NSSize(width: 68, height: 68), flipped: false) { _ in
            NSColor.systemIndigo.setFill()
            NSBezierPath(roundedRect: NSRect(x: 6, y: 6, width: 56, height: 56), xRadius: 13, yRadius: 13).fill()
            if let glyph {
                drawTintedMonochromeSymbol(glyph, in: NSRect(x: 18, y: 18, width: 32, height: 32), color: .white, flipped: false)
            }
            return true
        }
    }
}

extension NSView {
    func pinEdges(to parent: NSView) {
        translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(self)
        NSLayoutConstraint.activate([
            leadingAnchor.constraint(equalTo: parent.leadingAnchor),
            trailingAnchor.constraint(equalTo: parent.trailingAnchor),
            topAnchor.constraint(equalTo: parent.topAnchor),
            bottomAnchor.constraint(equalTo: parent.bottomAnchor),
        ])
    }

    @discardableResult
    func place<T: NSView>(_ view: T, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> T {
        view.translatesAutoresizingMaskIntoConstraints = true
        view.frame = NSRect(x: x, y: y, width: w, height: h)
        addSubview(view)
        return view
    }

    @discardableResult
    func addText(
        _ message: String,
        _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat,
        size: CGFloat = 14,
        weight: NSFont.Weight = .regular,
        secondary: Bool = false,
        alignment: NSTextAlignment = .center
    ) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: message)
        field.font = .systemFont(ofSize: size, weight: weight)
        field.alignment = alignment
        field.textColor = secondary ? .secondaryLabelColor : .labelColor
        field.isSelectable = false
        return place(field, x, y, w, h)
    }
}

// Mouse tracking highlights the cell directly, bypassing NSButton.isHighlighted's setter.
private final class LaunchButtonCell: NSButtonCell {
    var highlightChanged: (() -> Void)?
    override func highlight(_ flag: Bool, withFrame cellFrame: NSRect, in controlView: NSView) {
        super.highlight(flag, withFrame: cellFrame, in: controlView)
        highlightChanged?()
    }
}

final class LaunchActionButton: NSButton {
    private let onClick: (NSButton) -> Void
    private let primary: Bool
    private let customIcon: NSImage?
    private var symbolTint: NSColor?
    private var hot = false { didSet { updateFeedback() } }
    private let shading = CALayer()
    private(set) var isLoading = false
    private var pendingHide: DispatchWorkItem?
    private var tracking: NSTrackingArea?
    var contextMenuBuilder: (() -> NSMenu)?

    override func menu(for event: NSEvent) -> NSMenu? {
        contextMenuBuilder?() ?? super.menu(for: event)
    }

    override var isEnabled: Bool { didSet { if !isEnabled { hot = false } } }
    override var title: String {
        willSet { if title != newValue { GlassMotion.crossfade(self) } }
    }

    init(
        _ label: String,
        symbol: String? = nil,
        symbolTint: NSColor? = nil,
        appIcon: NSImage? = nil,
        primary: Bool = false,
        iconOnly: Bool = false,
        action: @escaping (NSButton) -> Void
    ) {
        self.onClick = action
        self.primary = primary
        self.symbolTint = symbolTint
        if let appIcon {
            let sized = (appIcon.copy() as? NSImage) ?? appIcon
            sized.size = NSSize(width: 16, height: 16)
            self.customIcon = sized
        } else {
            self.customIcon = nil
        }
        super.init(frame: .zero)
        let buttonCell = LaunchButtonCell(textCell: "")
        buttonCell.highlightChanged = { [weak self] in self?.updateFeedback() }
        cell = buttonCell
        wantsLayer = true
        shading.cornerCurve = .continuous
        layer?.addSublayer(shading)
        title = iconOnly ? "" : label
        setButtonType(.momentaryPushIn)
        setAccessibilityLabel(label)
        isBordered = false
        if let customIcon {
            image = customIcon
            imagePosition = iconOnly ? .imageOnly : .imageLeading
            imageHugsTitle = true
        } else if let symbol {
            image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 13, weight: .semibold))
            imagePosition = iconOnly ? .imageOnly : .imageLeading
            imageHugsTitle = true
        }
        if iconOnly { toolTip = label }
        font = .systemFont(ofSize: 13, weight: .medium)
        target = self
        self.action = #selector(tapped)
    }

    @objc private func tapped() { onClick(self) }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shading.frame = bounds.insetBy(dx: 0.6, dy: 0.6)
        shading.cornerRadius = imagePosition == .imageAbove ? 17 : shading.bounds.height / 2
        CATransaction.commit()
    }

    private func updateFeedback() {
        let pressed = isEnabled && isHighlighted
        let tint = pressed ? NSColor.black.withAlphaComponent(0.14)
            : NSColor.labelColor.withAlphaComponent(isEnabled && hot ? 0.045 : 0)
        GlassMotion.shade(shading, color: tint, pressed: pressed)
        if let layer { GlassMotion.feedback(layer, scale: pressed ? 0.975 : 1) }
    }

    func setLoading(_ active: Bool) {
        isLoading = active
        needsDisplay = true
        GlassMotion.breathe(layer, active: active, low: 0.73, delay: 0.24)
    }

    func setVisible(_ visible: Bool) {
        guard visible == (isHidden || pendingHide != nil) else { return }
        pendingHide?.cancel()
        pendingHide = nil
        setAccessibilityHidden(!visible)
        if !GlassMotion.enabled || window?.isVisible != true {
            layer?.removeAnimation(forKey: "exit")
            isHidden = !visible
        } else if visible {
            isHidden = false
            GlassMotion.enter(self, scale: 0.955, drop: 5)
        } else {
            pendingHide = GlassMotion.exit(self) { [weak self] in
                guard let self else { return }
                self.isHidden = true
                self.pendingHide = nil
                self.layer?.removeAnimation(forKey: "exit")
            }
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { pendingHide != nil ? nil : super.hitTest(point) }

    func updateAppearance(title newTitle: String, symbol: String? = nil, symbolTint newTint: NSColor? = nil) {
        title = newTitle
        setAccessibilityLabel(newTitle)
        if let symbol {
            image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 13, weight: .semibold))
        }
        if let newTint {
            symbolTint = newTint
        }
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { hot = true }
    override func mouseExited(with event: NSEvent) { hot = false }

    override func draw(_ dirtyRect: NSRect) {
        let tall = imagePosition == .imageAbove
        let radius = tall ? 17 : bounds.height / 2
        let area = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.6, dy: 0.6), xRadius: radius, yRadius: radius)
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let tint = primary ? NSColor.systemBlue : NSColor.white.withAlphaComponent(dark ? 0.10 : 0.62)
        NSGraphicsContext.saveGraphicsState()
        if !isEnabled && !isLoading { NSGraphicsContext.current?.cgContext.setAlpha(0.52) }
        tint.setFill()
        area.fill()
        (dark || primary ? NSColor.white.withAlphaComponent(0.19) : NSColor.black.withAlphaComponent(0.09)).setStroke()
        area.lineWidth = 0.75
        area.stroke()

        let ink: NSColor = primary ? .white : .labelColor
        let glyphInk: NSColor = primary ? .white : (symbolTint ?? ink)
        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byTruncatingTail
        para.alignment = tall ? .center : .left
        let style: [NSAttributedString.Key: Any] = [
            .font: font ?? NSFont.systemFont(ofSize: 13),
            .foregroundColor: ink,
            .paragraphStyle: para,
        ]
        let string = title as NSString
        let rawTextSize = string.size(withAttributes: style)
        let imageSize = image?.size ?? .zero
        let gap: CGFloat = image != nil && !title.isEmpty ? (tall ? 10 : 5) : 0
        let horizontalPad: CGFloat = 10
        let maxTextW = max(0, bounds.width - horizontalPad * 2 - (tall ? 0 : (imageSize.width + gap)))
        let textWidth = min(rawTextSize.width, maxTextW)
        let textSize = NSSize(width: textWidth, height: rawTextSize.height)
        let left = max(horizontalPad, bounds.midX - (imageSize.width + gap + textSize.width) / 2)
        let top = bounds.midY - (imageSize.height + gap + textSize.height) / 2
        let x = tall ? bounds.midX - imageSize.width / 2 : left
        let y = tall ? top : bounds.midY - imageSize.height / 2
        area.addClip()
        if let customIcon {
            customIcon.draw(
                in: NSRect(origin: NSPoint(x: x.rounded(), y: y.rounded()), size: imageSize),
                from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil
            )
        } else if let symbolImage = image {
            drawTintedMonochromeSymbol(
                symbolImage,
                in: NSRect(origin: NSPoint(x: x.rounded(), y: y.rounded()), size: imageSize),
                color: glyphInk,
                flipped: true
            )
        }
        let tx = tall ? max(horizontalPad, bounds.midX - textSize.width / 2) : left + imageSize.width + gap
        let ty = tall ? top + imageSize.height + gap : bounds.midY - textSize.height / 2
        string.draw(
            in: NSRect(x: tx.rounded(), y: ty.rounded(), width: ceil(textSize.width) + 2, height: ceil(textSize.height) + 1),
            withAttributes: style
        )
        NSGraphicsContext.restoreGraphicsState()
    }
}

final class LaunchTileButton: NSButton {
    let tileID: LaunchpadTileID
    private let iconView = NSImageView()
    private let statusRow = FlippedView()
    private let sheen = NSView()
    private let phase: TimeInterval
    private let nameField: NSTextField
    private let statusField = NSTextField(labelWithString: "")
    private let mark = NSImageView()
    private let onClick: () -> Void
    private var tracking: NSTrackingArea?
    private var hovering = false
    private(set) var status: LaunchTileStatus?
    private var pendingReveal: DispatchWorkItem?

    override var isFlipped: Bool { true }

    init(_ tileID: LaunchpadTileID, index: Int, action: @escaping () -> Void) {
        self.tileID = tileID
        self.onClick = action
        self.phase = Double(index) * 0.085
        self.nameField = NSTextField(labelWithString: tileID.tileCaption)
        super.init(frame: NSRect(x: 0, y: 0, width: 132, height: 122))
        let buttonCell = LaunchButtonCell(textCell: "")
        buttonCell.highlightChanged = { [weak self] in self?.updateMaterial() }
        cell = buttonCell
        title = ""
        isBordered = false
        setButtonType(.momentaryPushIn)
        wantsLayer = true
        layer?.cornerRadius = 18
        layer?.cornerCurve = .continuous
        sheen.wantsLayer = true
        sheen.layer?.cornerRadius = 18
        sheen.layer?.cornerCurve = .continuous
        sheen.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.045).cgColor
        iconView.wantsLayer = true
        statusRow.wantsLayer = true
        iconView.image = tileID.launchIcon
        iconView.imageScaling = .scaleProportionallyUpOrDown
        nameField.alignment = .center
        nameField.font = .systemFont(ofSize: 13, weight: .semibold)
        statusField.font = .systemFont(ofSize: 11.5, weight: .medium)
        for v in [sheen, iconView, nameField, statusRow] {
            v.setAccessibilityElement(false)
            addSubview(v)
        }
        for v in [statusField, mark] {
            v.setAccessibilityElement(false)
            statusRow.addSubview(v)
        }
        target = self
        self.action = #selector(tapped)
        setStatus(.checking)
    }

    @objc private func tapped() { onClick() }
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

    override func layout() {
        super.layout()
        let center = bounds.midX.rounded()
        sheen.frame = bounds.insetBy(dx: 2, dy: 2)
        iconView.frame = NSRect(x: center - 35, y: 4, width: 70, height: 70)
        nameField.frame = NSRect(x: 0, y: 76, width: bounds.width, height: 19)
        statusRow.frame = NSRect(x: 0, y: 97, width: bounds.width, height: 18)
        let width = ceil(statusField.intrinsicContentSize.width)
        let start = center - ((width + 14) / 2).rounded()
        mark.frame = NSRect(x: start, y: 2, width: 11, height: 13)
        statusField.frame = NSRect(x: start + 14, y: 0, width: width + 2, height: 18)
    }

    func setStatus(_ next: LaunchTileStatus, delay: TimeInterval = 0) {
        pendingReveal?.cancel()
        pendingReveal = nil
        guard status != next else { return }
        if status == .checking, delay > 0, GlassMotion.enabled {
            let work = DispatchWorkItem { [weak self] in self?.setStatus(next) }
            pendingReveal = work
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
            return
        }
        let resolved = status == .checking
        if status != nil { GlassMotion.crossfade(statusRow) }
        status = next
        let symbol: String
        let color: NSColor
        switch next {
        case .available, .bridgeRunning: (symbol, color) = ("checkmark", .systemGreen)
        case .remaining, .overseasRemaining, .confirm, .bridgeStopped, .bridgeNeedsUpgrade, .bridgeNeedsQwen, .bridgeOSBlocked(installed: true): (symbol, color) = ("circle.fill", .systemOrange)
        case .checking: (symbol, color) = ("ellipsis", .secondaryLabelColor)
        case .unsupported, .bridgeOSOnly, .bridgeOSBlocked(installed: false): (symbol, color) = ("minus.circle", .secondaryLabelColor)
        case .bridgeNotNeeded, .bridgeCovered: (symbol, color) = ("checkmark", .secondaryLabelColor)
        case .recovery: (symbol, color) = ("arrow.counterclockwise", .controlAccentColor)
        case .bridgeReady: (symbol, color) = ("bolt.fill", .controlAccentColor)
        }
        mark.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: symbol == "circle.fill" ? 6.5 : 10, weight: .bold))
        mark.contentTintColor = color
        statusField.textColor = NSColor(name: nil) { appearance in
            if color == NSColor.systemGreen || color == NSColor.systemOrange {
                let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                return color.blended(withFraction: dark ? 0.22 : 0.34, of: dark ? .white : .black) ?? color
            }
            return color
        }
        statusField.stringValue = next.label
        setAccessibilityLabel("\(nameField.stringValue)，\(next.label)")
        needsLayout = true
        updateLoading()
        if resolved, GlassMotion.enabled, let layer = statusRow.layer {
            layoutSubtreeIfNeeded()
            GlassMotion.spring(layer, from: GlassMotion.centered(layer, scale: 0.88))
        }
    }

    func refreshLocalization() {
        nameField.stringValue = tileID.tileCaption
        toolTip = tileID.tileCaption
        if let current = status {
            statusField.stringValue = current.label
            setAccessibilityLabel("\(nameField.stringValue)，\(current.label)")
        }
        needsLayout = true
    }

    func updateLoading() {
        if !GlassMotion.enabled, let work = pendingReveal {
            pendingReveal = nil
            work.perform()
            work.cancel()
            return
        }
        let active = status == .checking && GlassMotion.enabled
        if active { statusRow.layer?.removeAnimation(forKey: "settle") }
        GlassMotion.breathe(statusRow.layer, active: active, low: 0.50, delay: phase)
        GlassMotion.breathe(sheen.layer, active: active, low: 0.08, delay: phase)
        if GlassMotion.enabled && window != nil {
            GlassMotion.animate(0.16) { self.sheen.animator().alphaValue = active ? 1 : 0 }
        } else {
            sheen.alphaValue = active ? 1 : 0
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { hovering = true; updateMaterial() }
    override func mouseExited(with event: NSEvent) { hovering = false; updateMaterial() }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); updateMaterial() }

    private func updateMaterial() {
        guard let layer, let icon = iconView.layer else { return }
        let alpha: CGFloat = isHighlighted ? 0.10 : (hovering ? 0.05 : 0)
        GlassMotion.shade(layer, color: .labelColor.withAlphaComponent(alpha), pressed: isHighlighted)
        GlassMotion.feedback(icon, scale: isHighlighted ? 0.94 : (hovering ? 1.06 : 1))
    }
}

private final class AmbientTintView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        NSGradient(colors: [
            NSColor.systemCyan.withAlphaComponent(0.06),
            NSColor.systemPink.withAlphaComponent(dark ? 0.05 : 0.075),
            NSColor.systemIndigo.withAlphaComponent(0.08),
        ])?.draw(in: bounds, angle: 43)
    }
}

private final class ModalDimmer: NSVisualEffectView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

final class LaunchpadBackdropView: NSVisualEffectView {
    let grid = FlippedView()
    private let dimmer = ModalDimmer()
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        material = .underWindowBackground
        blendingMode = .behindWindow
        state = .active
        AmbientTintView().pinEdges(to: self)
        grid.frame = bounds
        grid.autoresizingMask = [.width, .height]
        addSubview(grid)
        dimmer.material = .headerView
        dimmer.state = .active
        dimmer.blendingMode = .withinWindow
        dimmer.wantsLayer = true
        dimmer.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.11).cgColor
        dimmer.setAccessibilityElement(false)
        dimmer.alphaValue = 0
        dimmer.pinEdges(to: self)
    }

    func setDimmed(_ dimmed: Bool) {
        let target: CGFloat = dimmed ? 1 : 0
        if GlassMotion.enabled {
            GlassMotion.animate(dimmed ? 0.20 : 0.16, curve: dimmed ? .easeOut : .easeIn) {
                self.dimmer.animator().alphaValue = target
            }
        } else {
            dimmer.alphaValue = target
        }
    }

    required init?(coder: NSCoder) { fatalError() }
}

final class GlassModalOverlay: NSView {
    let body = FlippedView()
    private let dismiss: () -> Void
    private let panel: GlassSurfaceView
    private var departing = false
    private weak var busySpinner: NSProgressIndicator?
    private weak var busyHalo: NSView?

    init(over parent: NSView, width: CGFloat, height: CGFloat, allowDismiss: Bool = true, dismiss: @escaping () -> Void) {
        self.dismiss = dismiss
        self.panel = GlassSurfaceView(cornerRadius: 23, fallbackMaterial: .popover)
        super.init(frame: parent.bounds)
        autoresizingMask = [.width, .height]
        wantsLayer = true
        addSubview(panel)
        NSLayoutConstraint.activate([
            panel.centerXAnchor.constraint(equalTo: centerXAnchor),
            panel.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -4),
            panel.widthAnchor.constraint(equalToConstant: width),
            panel.heightAnchor.constraint(equalToConstant: height),
        ])
        body.pinEdges(to: panel.contentContainer)
        if allowDismiss {
            let close = LaunchActionButton(L("关闭", ja: "閉じる", en: "Close"), symbol: "xmark", iconOnly: true) { _ in dismiss() }
            close.keyEquivalent = "\u{1b}"
            body.place(close, width - 43, 10, 31, 28)
        }
        parent.addSubview(self)
        parent.layoutSubtreeIfNeeded()
        GlassMotion.enter(panel, scale: 0.94, drop: 7, fade: 0.18)
    }

    func dismissAnimated() {
        departing = true
        setAccessibilityHidden(true)
        GlassMotion.exit(panel) { [weak self] in self?.removeFromSuperview() }
    }

    func addBusyIndicator() {
        let halo = body.place(NSView(), 164, 20, 44, 44)
        halo.wantsLayer = true
        halo.layer?.cornerRadius = 22
        halo.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.10).cgColor
        halo.layer?.shadowColor = NSColor.controlAccentColor.cgColor
        halo.layer?.shadowOpacity = 0.20
        halo.layer?.shadowRadius = 8
        halo.layer?.shadowOffset = .zero
        let spinner = body.place(NSProgressIndicator(), 170, 26, 32, 32)
        spinner.style = .spinning
        spinner.controlSize = .regular
        spinner.isDisplayedWhenStopped = true
        busySpinner = spinner
        busyHalo = halo
        updateBusyIndicator()
    }

    func updateBusyIndicator() {
        guard let spinner = busySpinner else { return }
        GlassMotion.breathe(busyHalo?.layer, active: GlassMotion.enabled, low: 0.33)
        if GlassMotion.enabled { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        departing ? nil : super.hitTest(point)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        !departing && super.performKeyEquivalent(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        if !departing && !panel.frame.contains(convert(event.locationInWindow, from: nil)) {
            dismiss()
        }
    }

    required init?(coder: NSCoder) { fatalError() }
}

func makeChoiceTile(
    _ title: String,
    symbol: String,
    primary: Bool,
    symbolTint: NSColor? = nil,
    action: @escaping (NSButton) -> Void
) -> NSButton {
    let button = LaunchActionButton(title, symbol: symbol, symbolTint: symbolTint, primary: primary, action: action)
    button.font = .systemFont(ofSize: 13.5, weight: .semibold)
    button.imagePosition = .imageAbove
    let cfg = NSImage.SymbolConfiguration(pointSize: 28, weight: .medium)
    button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
        .withSymbolConfiguration(cfg)
    return button
}

/// Compact appearance-aware metric tile used inside the Proxy Cleanliness modal.
final class CleanlinessMetricTileView: NSView {
    private let dot = NSView()
    private let titleField = NSTextField(labelWithString: "")
    private let valueField = NSTextField(labelWithString: "")
    private let status: CheckItemStatus

    override var isFlipped: Bool { true }

    init(metric: ProxyCleanlinessMetric) {
        self.status = metric.status
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 11
        layer?.cornerCurve = .continuous

        dot.wantsLayer = true
        dot.layer?.cornerRadius = 3.5
        dot.frame = NSRect(x: 11, y: 10, width: 7, height: 7)

        titleField.stringValue = metric.title
        titleField.font = .systemFont(ofSize: 10.5, weight: .medium)
        titleField.textColor = .secondaryLabelColor
        titleField.lineBreakMode = .byTruncatingTail
        titleField.frame = NSRect(x: 23, y: 6, width: 185, height: 14)

        valueField.stringValue = metric.value
        valueField.font = .systemFont(ofSize: 12.5, weight: .semibold)
        valueField.textColor = .labelColor
        valueField.lineBreakMode = .byTruncatingTail
        valueField.frame = NSRect(x: 11, y: 22, width: 196, height: 17)
        valueField.toolTip = metric.value

        addSubview(dot)
        addSubview(titleField)
        addSubview(valueField)
        setAccessibilityElement(true)
        setAccessibilityLabel("\(metric.title)：\(metric.value)")
        updateLayer()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
        updateLayer()
    }

    override func updateLayer() {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        layer?.backgroundColor = (dark ? NSColor.white.withAlphaComponent(0.055) : NSColor.white.withAlphaComponent(0.62)).cgColor
        layer?.borderWidth = 0.75
        layer?.borderColor = (dark ? NSColor.white.withAlphaComponent(0.11) : NSColor.black.withAlphaComponent(0.075)).cgColor
        let dotColor: NSColor
        switch status {
        case .pass: dotColor = .systemGreen
        case .warning: dotColor = .systemOrange
        case .fail: dotColor = .systemRed
        case .pending, .info: dotColor = .systemBlue
        }
        dot.layer?.backgroundColor = dotColor.cgColor
    }
}

/// Compact 1-row Apple Model CDN status strip with an inline action button inside the Cleanliness modal.
final class AppleCDNStatusStripView: NSView {
    private let dot = NSView()
    private let textField = NSTextField(labelWithString: "")
    private let status: CheckItemStatus

    override var isFlipped: Bool { true }

    init(
        text: String,
        status: CheckItemStatus,
        actionTitle: String,
        onAction: @escaping (NSButton) -> Void
    ) {
        self.status = status
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 11
        layer?.cornerCurve = .continuous

        dot.wantsLayer = true
        dot.layer?.cornerRadius = 3.5
        dot.frame = NSRect(x: 11, y: 13.5, width: 7, height: 7)

        textField.stringValue = text
        textField.font = .systemFont(ofSize: 11.5, weight: .medium)
        textField.textColor = .labelColor
        textField.lineBreakMode = .byTruncatingTail
        textField.toolTip = text
        textField.frame = NSRect(x: 24, y: 8.5, width: 304, height: 17)

        let btn = LaunchActionButton(actionTitle, action: onAction)
        btn.font = .systemFont(ofSize: 11, weight: .medium)
        btn.frame = NSRect(x: 334, y: 4.5, width: 104, height: 25)

        addSubview(dot)
        addSubview(textField)
        addSubview(btn)
        updateLayer()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
        updateLayer()
    }

    override func updateLayer() {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        layer?.backgroundColor = (dark ? NSColor.white.withAlphaComponent(0.055) : NSColor.white.withAlphaComponent(0.62)).cgColor
        layer?.borderWidth = 0.75
        layer?.borderColor = (dark ? NSColor.white.withAlphaComponent(0.11) : NSColor.black.withAlphaComponent(0.075)).cgColor
        let dotColor: NSColor
        switch status {
        case .pass: dotColor = .systemGreen
        case .warning: dotColor = .systemOrange
        case .fail: dotColor = .systemRed
        case .pending, .info: dotColor = .systemBlue
        }
        dot.layer?.backgroundColor = dotColor.cgColor
    }
}

enum FeedbackAssetLoader {
    static var testResourceDirectory: URL?

    static func bundledImage(named name: String, ext: String) -> NSImage? {
        qrImage(named: name, ext: ext)
    }

    static func qrImage(named name: String, ext: String) -> NSImage? {
        if let url = Bundle.main.url(forResource: name, withExtension: ext),
           let image = NSImage(contentsOf: url) {
            return image
        }
        if let dir = testResourceDirectory {
            let url = dir.appendingPathComponent("\(name).\(ext)")
            if let image = NSImage(contentsOf: url) {
                return image
            }
        }
        let cwdURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/\(name).\(ext)")
        if let image = NSImage(contentsOf: cwdURL) {
            return image
        }
        return nil
    }
}

/// Appearance-aware flipped frosted card container used inside the Feedback modal.
final class FeedbackCardView: NSView {
    enum Tone {
        case accent
        case neutral
        case subtle
    }

    private let tone: Tone
    override var isFlipped: Bool { true }

    init(cornerRadius: CGFloat = 14, tone: Tone = .neutral) {
        self.tone = tone
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = cornerRadius
        layer?.cornerCurve = .continuous
        updateLayer()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
        updateLayer()
    }

    override func updateLayer() {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        switch tone {
        case .accent:
            layer?.backgroundColor = (dark
                ? NSColor.controlAccentColor.withAlphaComponent(0.11)
                : NSColor.white.withAlphaComponent(0.76)).cgColor
            layer?.borderWidth = 1.15
            layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(dark ? 0.50 : 0.34).cgColor
        case .neutral:
            layer?.backgroundColor = (dark
                ? NSColor.white.withAlphaComponent(0.055)
                : NSColor.white.withAlphaComponent(0.64)).cgColor
            layer?.borderWidth = 0.75
            layer?.borderColor = (dark
                ? NSColor.white.withAlphaComponent(0.11)
                : NSColor.black.withAlphaComponent(0.075)).cgColor
        case .subtle:
            layer?.backgroundColor = (dark
                ? NSColor.white.withAlphaComponent(0.04)
                : NSColor.white.withAlphaComponent(0.56)).cgColor
            layer?.borderWidth = 0.75
            layer?.borderColor = (dark
                ? NSColor.white.withAlphaComponent(0.09)
                : NSColor.black.withAlphaComponent(0.065)).cgColor
        }
    }
}

/// Crisp white rounded QR tile that stays reliably scannable in both Light and Dark Mode, with click-to-zoom feedback.
final class FeedbackQRButton: NSButton {
    private let qrView = NSImageView()
    private let onClick: () -> Void
    private var hot = false { didSet { updateFeedback() } }
    private var tracking: NSTrackingArea?

    override var isFlipped: Bool { true }

    init(image: NSImage?, accessibilityLabel: String, inset: CGFloat = 5, action: @escaping () -> Void) {
        self.onClick = action
        super.init(frame: .zero)
        let buttonCell = LaunchButtonCell(textCell: "")
        buttonCell.highlightChanged = { [weak self] in self?.updateFeedback() }
        cell = buttonCell
        title = ""
        isBordered = false
        setButtonType(.momentaryPushIn)
        setAccessibilityLabel(accessibilityLabel)
        toolTip = L("点击放大二维码", ja: "クリックして QR コードを拡大", en: "Click to enlarge QR code")
        wantsLayer = true
        layer?.backgroundColor = NSColor.white.cgColor
        layer?.cornerRadius = 10
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 0.75
        layer?.borderColor = NSColor.black.withAlphaComponent(0.09).cgColor

        if let image {
            qrView.image = image
            qrView.imageScaling = .scaleProportionallyUpOrDown
        } else {
            qrView.image = NSImage(systemSymbolName: "qrcode", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 38, weight: .regular))
            qrView.contentTintColor = .secondaryLabelColor
        }
        qrView.setAccessibilityElement(false)
        qrView.autoresizingMask = [.width, .height]
        qrView.frame = bounds.insetBy(dx: inset, dy: inset)
        addSubview(qrView)

        target = self
        self.action = #selector(tapped)
    }

    @objc private func tapped() { onClick() }
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

    override func layout() {
        super.layout()
        let pad: CGFloat = bounds.width > 150 ? 8 : 4
        qrView.frame = bounds.insetBy(dx: pad, dy: pad)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { hot = true }
    override func mouseExited(with event: NSEvent) { hot = false }

    private func updateFeedback() {
        guard let layer else { return }
        let pressed = isEnabled && isHighlighted
        layer.borderColor = (pressed || hot
            ? NSColor.controlAccentColor.withAlphaComponent(0.55)
            : NSColor.black.withAlphaComponent(0.09)).cgColor
        GlassMotion.feedback(layer, scale: pressed ? 0.96 : (hot ? 1.03 : 1))
    }
}

/// Tactile Apple-Dock-style social shortcut button used in the About modal (matching Touyin B1 social dock).
final class AboutSocialDockButton: NSButton {
    enum IconPlateStyle {
        case standard
        case darkRing
        case whiteSquircle
    }

    private let iconPlate = NSView()
    private let iconView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let subLabel = NSTextField(labelWithString: "")
    private let defaultSubTitle: String
    private let plateStyle: IconPlateStyle
    private let onClick: (AboutSocialDockButton) -> Void
    private let shading = CALayer()
    private var hot = false { didSet { updateFeedback() } }
    private var tracking: NSTrackingArea?
    private var flashWork: DispatchWorkItem?

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }

    var dockSubDisplayWidth: CGFloat { subLabel.frame.width }
    var dockSubNeededWidth: CGFloat { ceil(subLabel.fittingSize.width) }

    init(
        title: String,
        subtitle: String,
        image: NSImage?,
        fallbackSymbol: String,
        plateStyle: IconPlateStyle = .standard,
        toolTip: String,
        action: @escaping (AboutSocialDockButton) -> Void
    ) {
        self.defaultSubTitle = subtitle
        self.plateStyle = plateStyle
        self.onClick = action
        super.init(frame: .zero)

        let buttonCell = LaunchButtonCell(textCell: "")
        buttonCell.highlightChanged = { [weak self] in self?.updateFeedback() }
        cell = buttonCell
        self.title = ""
        isBordered = false
        setButtonType(.momentaryPushIn)
        setAccessibilityLabel("\(title) \(subtitle)")
        self.toolTip = toolTip

        wantsLayer = true
        shading.cornerRadius = 11
        shading.cornerCurve = .continuous
        layer?.addSublayer(shading)

        iconPlate.wantsLayer = true
        iconPlate.layer?.cornerRadius = 9
        iconPlate.layer?.cornerCurve = .continuous
        iconPlate.layer?.masksToBounds = true
        addSubview(iconPlate)

        if let image {
            iconView.image = image
            iconView.imageScaling = .scaleProportionallyUpOrDown
        } else {
            iconView.image = NSImage(systemSymbolName: fallbackSymbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 18, weight: .semibold))
            iconView.contentTintColor = .controlAccentColor
        }
        iconView.setAccessibilityElement(false)
        iconPlate.addSubview(iconView)

        titleLabel.stringValue = title
        titleLabel.font = .systemFont(ofSize: 10.5, weight: .semibold)
        titleLabel.alignment = .center
        titleLabel.textColor = .labelColor
        titleLabel.lineBreakMode = .byTruncatingTail
        addSubview(titleLabel)

        subLabel.stringValue = subtitle
        subLabel.font = .systemFont(ofSize: 8.8, weight: .regular)
        subLabel.alignment = .center
        subLabel.textColor = .secondaryLabelColor
        subLabel.lineBreakMode = .byTruncatingTail
        addSubview(subLabel)

        target = self
        self.action = #selector(tapped)
        updateLayer()
    }

    required init?(coder: NSCoder) { fatalError() }
    @objc private func tapped() { onClick(self) }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shading.frame = bounds
        CATransaction.commit()
        let iconSide: CGFloat = bounds.height <= 72 ? 30 : 34
        let iconY: CGFloat = bounds.height <= 72 ? 4 : 6
        iconPlate.frame = NSRect(x: ((bounds.width - iconSide) / 2).rounded(), y: iconY, width: iconSide, height: iconSide)
        let inset: CGFloat = (plateStyle == .whiteSquircle) ? 3 : 0
        iconView.frame = iconPlate.bounds.insetBy(dx: inset, dy: inset)
        let titleY: CGFloat = iconY + iconSide + 3
        titleLabel.frame = NSRect(x: 1, y: titleY, width: bounds.width - 2, height: 14)
        subLabel.frame = NSRect(x: 1, y: titleY + 15, width: bounds.width - 2, height: 13)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
        updateLayer()
    }

    override func updateLayer() {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        switch plateStyle {
        case .standard:
            iconPlate.layer?.backgroundColor = NSColor.clear.cgColor
            iconPlate.layer?.borderWidth = 0
        case .darkRing:
            iconPlate.layer?.backgroundColor = NSColor.black.cgColor
            iconPlate.layer?.borderWidth = dark ? 0.85 : 0
            iconPlate.layer?.borderColor = NSColor.white.withAlphaComponent(0.24).cgColor
        case .whiteSquircle:
            iconPlate.layer?.backgroundColor = NSColor.white.cgColor
            iconPlate.layer?.borderWidth = 0.65
            iconPlate.layer?.borderColor = (dark ? NSColor.white.withAlphaComponent(0.20) : NSColor.black.withAlphaComponent(0.08)).cgColor
        }
    }

    func flashCopied(_ copiedText: String) {
        flashWork?.cancel()
        subLabel.stringValue = copiedText
        subLabel.textColor = .systemGreen
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.subLabel.stringValue = self.defaultSubTitle
            self.subLabel.textColor = .secondaryLabelColor
        }
        flashWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: work)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { hot = true }
    override func mouseExited(with event: NSEvent) { hot = false }

    private func updateFeedback() {
        let pressed = isEnabled && isHighlighted
        let tint = pressed
            ? NSColor.labelColor.withAlphaComponent(0.11)
            : NSColor.labelColor.withAlphaComponent(hot ? 0.055 : 0)
        GlassMotion.shade(shading, color: tint, pressed: pressed)
        if let layer { GlassMotion.feedback(layer, scale: pressed ? 0.95 : (hot ? 1.03 : 1)) }
    }
}

/// Tactile grouped link row used in the About modal for websites, repository, update check, and email.
final class AboutLinkRowButton: NSButton {
    private let iconView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let metaLabel = NSTextField(labelWithString: "")
    private let defaultMeta: String
    private let isAccented: Bool
    private let accentTint: NSColor
    private let onClick: (AboutLinkRowButton) -> Void
    private let shading = CALayer()
    private var hot = false { didSet { updateFeedback() } }
    private var tracking: NSTrackingArea?
    private var flashWork: DispatchWorkItem?

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }

    var rowTitle: String { titleLabel.stringValue }
    var rowMeta: String { metaLabel.stringValue }
    var titleDisplayWidth: CGFloat { titleLabel.frame.width }
    var titleNeededWidth: CGFloat { ceil(titleLabel.fittingSize.width) }
    var metaDisplayWidth: CGFloat { metaLabel.frame.width }
    var metaNeededWidth: CGFloat { ceil(metaLabel.fittingSize.width) }

    init(
        title: String,
        meta: String,
        symbol: String,
        symbolTint: NSColor,
        highlighted: Bool = false,
        accentTint: NSColor = .controlAccentColor,
        toolTip: String? = nil,
        action: @escaping (AboutLinkRowButton) -> Void
    ) {
        self.defaultMeta = meta
        self.isAccented = highlighted
        self.accentTint = accentTint
        self.onClick = action
        super.init(frame: .zero)

        let buttonCell = LaunchButtonCell(textCell: "")
        buttonCell.highlightChanged = { [weak self] in self?.updateFeedback() }
        cell = buttonCell
        self.title = ""
        isBordered = false
        setButtonType(.momentaryPushIn)
        setAccessibilityLabel("\(title) \(meta)")
        self.toolTip = toolTip

        wantsLayer = true
        shading.cornerRadius = 9
        shading.cornerCurve = .continuous
        layer?.addSublayer(shading)

        iconView.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 13, weight: .semibold))
        iconView.contentTintColor = symbolTint
        iconView.setAccessibilityElement(false)
        addSubview(iconView)

        titleLabel.stringValue = title
        titleLabel.font = .systemFont(ofSize: 12, weight: .medium)
        titleLabel.textColor = .labelColor
        titleLabel.alignment = .left
        titleLabel.lineBreakMode = .byTruncatingTail
        addSubview(titleLabel)

        metaLabel.stringValue = meta
        metaLabel.font = .monospacedSystemFont(ofSize: 10, weight: .regular)
        metaLabel.textColor = .secondaryLabelColor
        metaLabel.alignment = .right
        metaLabel.lineBreakMode = .byTruncatingTail
        addSubview(metaLabel)

        target = self
        self.action = #selector(tapped)
        updateLayer()
    }

    required init?(coder: NSCoder) { fatalError() }
    @objc private func tapped() { onClick(self) }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shading.frame = bounds
        CATransaction.commit()
        let midY = bounds.height / 2
        iconView.frame = NSRect(x: 9, y: (midY - 9).rounded(), width: 18, height: 18)
        let titleX: CGFloat = 31
        let rightPad: CGFloat = 8
        let gap: CGFloat = 4
        let naturalTitleW = ceil(titleLabel.fittingSize.width) + 2
        let naturalMetaW = ceil(metaLabel.fittingSize.width) + 2
        let availW = max(80, bounds.width - titleX - rightPad - gap)
        let titleW: CGFloat
        let metaW: CGFloat
        if naturalTitleW + naturalMetaW <= availW {
            titleW = naturalTitleW
            metaW = availW - titleW
        } else {
            titleW = min(naturalTitleW, max(62, floor(availW * 0.44)))
            metaW = max(56, availW - titleW)
        }
        titleLabel.frame = NSRect(x: titleX, y: (midY - 8).rounded(), width: titleW, height: 16)
        metaLabel.frame = NSRect(x: bounds.width - metaW - rightPad, y: (midY - 7).rounded(), width: metaW, height: 14)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
        updateLayer()
    }

    override func updateLayer() {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        if isAccented {
            layer?.backgroundColor = accentTint.withAlphaComponent(dark ? 0.16 : 0.085).cgColor
            layer?.borderWidth = 0.85
            layer?.borderColor = accentTint.withAlphaComponent(dark ? 0.42 : 0.28).cgColor
        } else {
            layer?.backgroundColor = (dark ? NSColor.white.withAlphaComponent(0.03) : NSColor.black.withAlphaComponent(0.022)).cgColor
            layer?.borderWidth = 0
        }
        layer?.cornerRadius = 9
        layer?.cornerCurve = .continuous
    }

    func flashMeta(_ text: String, tint: NSColor = .systemGreen) {
        flashWork?.cancel()
        metaLabel.stringValue = text
        metaLabel.textColor = tint
        needsLayout = true
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.metaLabel.stringValue = self.defaultMeta
            self.metaLabel.textColor = .secondaryLabelColor
            self.needsLayout = true
        }
        flashWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: work)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { hot = true }
    override func mouseExited(with event: NSEvent) { hot = false }

    private func updateFeedback() {
        let pressed = isEnabled && isHighlighted
        let tint = pressed
            ? NSColor.labelColor.withAlphaComponent(0.11)
            : NSColor.labelColor.withAlphaComponent(hot ? 0.055 : 0)
        GlassMotion.shade(shading, color: tint, pressed: pressed)
        if let layer { GlassMotion.feedback(layer, scale: pressed ? 0.985 : 1) }
    }
}

/// Clickable circular collaborator avatar with glass hairline ring and spring hover feedback.
final class AboutAvatarButton: NSButton {
    private let avatarView = NSImageView()
    private let onClick: () -> Void
    private var hot = false { didSet { updateFeedback() } }
    private var tracking: NSTrackingArea?

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }

    init(image: NSImage?, accessibilityLabel: String, toolTip: String, action: @escaping () -> Void) {
        self.onClick = action
        super.init(frame: .zero)
        let buttonCell = LaunchButtonCell(textCell: "")
        buttonCell.highlightChanged = { [weak self] in self?.updateFeedback() }
        cell = buttonCell
        title = ""
        isBordered = false
        setButtonType(.momentaryPushIn)
        setAccessibilityLabel(accessibilityLabel)
        self.toolTip = toolTip

        wantsLayer = true
        layer?.masksToBounds = true
        layer?.borderWidth = 1.25

        if let image {
            avatarView.image = image
            avatarView.imageScaling = .scaleProportionallyUpOrDown
        } else {
            avatarView.image = NSImage(systemSymbolName: "person.crop.circle.fill", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 32, weight: .regular))
            avatarView.contentTintColor = .secondaryLabelColor
        }
        avatarView.setAccessibilityElement(false)
        addSubview(avatarView)

        target = self
        self.action = #selector(tapped)
        updateLayer()
    }

    required init?(coder: NSCoder) { fatalError() }
    @objc private func tapped() { onClick() }
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

    override func layout() {
        super.layout()
        layer?.cornerRadius = min(bounds.width, bounds.height) / 2
        avatarView.frame = bounds
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
        updateLayer()
    }

    override func updateLayer() {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        layer?.borderColor = (hot
            ? NSColor.controlAccentColor.withAlphaComponent(0.75)
            : (dark ? NSColor.white.withAlphaComponent(0.24) : NSColor.black.withAlphaComponent(0.14))).cgColor
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { hot = true }
    override func mouseExited(with event: NSEvent) { hot = false }

    private func updateFeedback() {
        updateLayer()
        let pressed = isEnabled && isHighlighted
        if let layer { GlassMotion.feedback(layer, scale: pressed ? 0.94 : (hot ? 1.05 : 1)) }
    }
}

/// Prominent featured official-website card in the About modal (yushu.ing), designed to pop immediately on first glance.
final class AboutWebsiteHeroButton: NSButton {
    private let logoPlate = NSView()
    private let logoView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let urlLabel = NSTextField(labelWithString: "")
    private let ctaPill = NSView()
    private let ctaLabel = NSTextField(labelWithString: "")
    private let shading = CALayer()
    private let onClick: () -> Void
    private var hot = false { didSet { updateFeedback() } }
    private var tracking: NSTrackingArea?

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }

    var heroTitleDisplayWidth: CGFloat { titleLabel.frame.width }
    var heroTitleNeededWidth: CGFloat { ceil(titleLabel.fittingSize.width) }
    var heroCTADisplayWidth: CGFloat { ctaLabel.frame.width }
    var heroCTANeededWidth: CGFloat { ceil(ctaLabel.fittingSize.width) }

    init(
        title: String,
        urlDisplay: String,
        ctaText: String,
        logo: NSImage?,
        toolTip: String,
        action: @escaping () -> Void
    ) {
        self.onClick = action
        super.init(frame: .zero)
        let buttonCell = LaunchButtonCell(textCell: "")
        buttonCell.highlightChanged = { [weak self] in self?.updateFeedback() }
        cell = buttonCell
        self.title = ""
        isBordered = false
        setButtonType(.momentaryPushIn)
        setAccessibilityLabel("\(title) \(urlDisplay)")
        self.toolTip = toolTip

        wantsLayer = true
        layer?.cornerRadius = 11
        layer?.cornerCurve = .continuous
        shading.cornerRadius = 11
        shading.cornerCurve = .continuous
        layer?.addSublayer(shading)

        logoPlate.wantsLayer = true
        logoPlate.layer?.backgroundColor = NSColor.white.cgColor
        logoPlate.layer?.cornerRadius = 8
        logoPlate.layer?.cornerCurve = .continuous
        logoPlate.layer?.masksToBounds = true
        logoPlate.layer?.borderWidth = 0.65
        logoPlate.layer?.borderColor = NSColor.systemBlue.withAlphaComponent(0.24).cgColor
        addSubview(logoPlate)

        if let logo {
            logoView.image = logo
            logoView.imageScaling = .scaleProportionallyUpOrDown
        } else {
            logoView.image = NSImage(systemSymbolName: "globe", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 16, weight: .semibold))
            logoView.contentTintColor = .systemBlue
        }
        logoView.setAccessibilityElement(false)
        logoPlate.addSubview(logoView)

        titleLabel.stringValue = title
        titleLabel.font = .systemFont(ofSize: 12, weight: .bold)
        titleLabel.textColor = .labelColor
        titleLabel.alignment = .left
        titleLabel.lineBreakMode = .byTruncatingTail
        addSubview(titleLabel)

        urlLabel.stringValue = urlDisplay
        urlLabel.font = .monospacedSystemFont(ofSize: 10.5, weight: .semibold)
        urlLabel.textColor = .systemBlue
        urlLabel.alignment = .left
        urlLabel.lineBreakMode = .byTruncatingTail
        addSubview(urlLabel)

        ctaPill.wantsLayer = true
        ctaPill.layer?.backgroundColor = NSColor.systemBlue.cgColor
        ctaPill.layer?.cornerRadius = 12
        ctaPill.layer?.cornerCurve = .continuous
        addSubview(ctaPill)

        ctaLabel.stringValue = ctaText
        ctaLabel.font = .systemFont(ofSize: 10.5, weight: .semibold)
        ctaLabel.textColor = .white
        ctaLabel.alignment = .center
        ctaLabel.lineBreakMode = .byTruncatingTail
        ctaPill.addSubview(ctaLabel)

        target = self
        self.action = #selector(tapped)
        updateLayer()
    }

    required init?(coder: NSCoder) { fatalError() }
    @objc private func tapped() { onClick() }
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shading.frame = bounds
        CATransaction.commit()

        let logoSide: CGFloat = 28
        logoPlate.frame = NSRect(x: 9, y: ((bounds.height - logoSide) / 2).rounded(), width: logoSide, height: logoSide)
        logoView.frame = logoPlate.bounds.insetBy(dx: 2, dy: 2)

        let ctaTextW = ceil(ctaLabel.fittingSize.width) + 2
        let ctaW = min(92, max(62, ctaTextW + 14))
        let ctaH: CGFloat = 24
        ctaPill.frame = NSRect(x: bounds.width - ctaW - 9, y: ((bounds.height - ctaH) / 2).rounded(), width: ctaW, height: ctaH)
        ctaLabel.frame = NSRect(x: 4, y: ((ctaH - 14) / 2).rounded(), width: ctaW - 8, height: 14)

        let textX: CGFloat = 45
        let textW = max(60, ctaPill.frame.minX - textX - 6)
        titleLabel.frame = NSRect(x: textX, y: 7, width: textW, height: 15)
        urlLabel.frame = NSRect(x: textX, y: 23, width: textW, height: 14)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
        updateLayer()
    }

    override func updateLayer() {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        layer?.backgroundColor = NSColor.systemBlue.withAlphaComponent(dark ? 0.22 : 0.11).cgColor
        layer?.borderWidth = 1.15
        layer?.borderColor = NSColor.systemBlue.withAlphaComponent(dark ? 0.56 : 0.40).cgColor
        urlLabel.textColor = dark ? NSColor(calibratedRed: 0.44, green: 0.72, blue: 1.0, alpha: 1.0) : .systemBlue
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { hot = true }
    override func mouseExited(with event: NSEvent) { hot = false }

    private func updateFeedback() {
        let pressed = isEnabled && isHighlighted
        let tint = pressed
            ? NSColor.systemBlue.withAlphaComponent(0.18)
            : NSColor.systemBlue.withAlphaComponent(hot ? 0.08 : 0)
        GlassMotion.shade(shading, color: tint, pressed: pressed)
        if let layer { GlassMotion.feedback(layer, scale: pressed ? 0.975 : (hot ? 1.015 : 1)) }
    }
}

/// Full-width warm amber glass support banner in the About modal for Yushu Studio's official self-operated shop (shop.xiaoyu.ing).
final class AboutShopBannerButton: NSButton {
    private let iconPlate = NSView()
    private let iconView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let tagPill = NSView()
    private let tagLabel = NSTextField(labelWithString: "")
    private let domainLabel = NSTextField(labelWithString: "")
    private let subtitleLabel = NSTextField(labelWithString: "")
    private let ctaPill = NSView()
    private let ctaLabel = NSTextField(labelWithString: "")
    private let shading = CALayer()
    private let onClick: () -> Void
    private var hot = false { didSet { updateFeedback() } }
    private var tracking: NSTrackingArea?

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }

    var shopTitleDisplayWidth: CGFloat { titleLabel.frame.width }
    var shopTitleNeededWidth: CGFloat { ceil(titleLabel.fittingSize.width) }
    var shopTagDisplayWidth: CGFloat { tagLabel.frame.width }
    var shopTagNeededWidth: CGFloat { ceil(tagLabel.fittingSize.width) }
    var shopDomainDisplayWidth: CGFloat { domainLabel.frame.width }
    var shopDomainNeededWidth: CGFloat { ceil(domainLabel.fittingSize.width) }
    var shopSubDisplayWidth: CGFloat { subtitleLabel.frame.width }
    var shopSubNeededWidth: CGFloat { ceil(subtitleLabel.fittingSize.width) }
    var shopCTADisplayWidth: CGFloat { ctaLabel.frame.width }
    var shopCTANeededWidth: CGFloat { ceil(ctaLabel.fittingSize.width) }

    init(
        title: String,
        tagText: String,
        domainDisplay: String,
        subtitle: String,
        ctaText: String,
        toolTip: String,
        action: @escaping () -> Void
    ) {
        self.onClick = action
        super.init(frame: .zero)
        let buttonCell = LaunchButtonCell(textCell: "")
        buttonCell.highlightChanged = { [weak self] in self?.updateFeedback() }
        cell = buttonCell
        self.title = ""
        isBordered = false
        setButtonType(.momentaryPushIn)
        setAccessibilityLabel("\(title) \(tagText) \(domainDisplay)")
        self.toolTip = toolTip

        wantsLayer = true
        layer?.cornerRadius = 13
        layer?.cornerCurve = .continuous
        shading.cornerRadius = 13
        shading.cornerCurve = .continuous
        layer?.addSublayer(shading)

        iconPlate.wantsLayer = true
        iconPlate.layer?.cornerRadius = 9
        iconPlate.layer?.cornerCurve = .continuous
        iconPlate.layer?.masksToBounds = true
        addSubview(iconPlate)

        iconView.image = NSImage(systemSymbolName: "bag.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 15, weight: .semibold))
        iconView.contentTintColor = .white
        iconView.imageAlignment = .alignCenter
        iconView.setAccessibilityElement(false)
        iconPlate.addSubview(iconView)

        titleLabel.stringValue = title
        titleLabel.font = .systemFont(ofSize: 12.5, weight: .bold)
        titleLabel.textColor = .labelColor
        titleLabel.alignment = .left
        titleLabel.lineBreakMode = .byTruncatingTail
        addSubview(titleLabel)

        tagPill.wantsLayer = true
        tagPill.layer?.cornerRadius = 8.5
        tagPill.layer?.cornerCurve = .continuous
        addSubview(tagPill)

        tagLabel.stringValue = tagText
        tagLabel.font = .systemFont(ofSize: 9.5, weight: .semibold)
        tagLabel.alignment = .center
        tagLabel.lineBreakMode = .byTruncatingTail
        tagPill.addSubview(tagLabel)

        domainLabel.stringValue = domainDisplay
        domainLabel.font = .monospacedSystemFont(ofSize: 10, weight: .semibold)
        domainLabel.alignment = .left
        domainLabel.lineBreakMode = .byTruncatingTail
        addSubview(domainLabel)

        subtitleLabel.stringValue = subtitle
        subtitleLabel.font = .systemFont(ofSize: 10.5, weight: .regular)
        subtitleLabel.textColor = .secondaryLabelColor
        subtitleLabel.alignment = .left
        subtitleLabel.lineBreakMode = .byTruncatingTail
        addSubview(subtitleLabel)

        ctaPill.wantsLayer = true
        ctaPill.layer?.cornerRadius = 12
        ctaPill.layer?.cornerCurve = .continuous
        addSubview(ctaPill)

        ctaLabel.stringValue = ctaText
        ctaLabel.font = .systemFont(ofSize: 10.5, weight: .semibold)
        ctaLabel.textColor = .white
        ctaLabel.alignment = .center
        ctaLabel.lineBreakMode = .byTruncatingTail
        ctaPill.addSubview(ctaLabel)

        target = self
        self.action = #selector(tapped)
        updateLayer()
    }

    required init?(coder: NSCoder) { fatalError() }
    @objc private func tapped() { onClick() }
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shading.frame = bounds
        CATransaction.commit()

        let iconSide: CGFloat = 32
        iconPlate.frame = NSRect(x: 10, y: ((bounds.height - iconSide) / 2).rounded(), width: iconSide, height: iconSide)
        iconView.frame = iconPlate.bounds.insetBy(dx: 5, dy: 5)

        let ctaTextW = ceil(ctaLabel.fittingSize.width) + 2
        let ctaW = min(98, max(72, ctaTextW + 16))
        let ctaH: CGFloat = 24
        ctaPill.frame = NSRect(x: bounds.width - ctaW - 10, y: ((bounds.height - ctaH) / 2).rounded(), width: ctaW, height: ctaH)
        ctaLabel.frame = NSRect(x: 4, y: ((ctaH - 14) / 2).rounded(), width: ctaW - 8, height: 14)

        let textX: CGFloat = 52
        let maxTextRight = ctaPill.frame.minX - 10
        let availW = max(120, maxTextRight - textX)

        let titleW = min(ceil(titleLabel.fittingSize.width) + 2, availW * 0.45)
        titleLabel.frame = NSRect(x: textX, y: 8, width: titleW, height: 16)

        let tagTextW = ceil(tagLabel.fittingSize.width) + 2
        let tagW = min(tagTextW + 12, max(44, maxTextRight - (titleLabel.frame.maxX + 6)))
        let tagH: CGFloat = 16
        tagPill.frame = NSRect(x: titleLabel.frame.maxX + 6, y: 8, width: tagW, height: tagH)
        tagLabel.frame = NSRect(x: 5, y: 1.5, width: max(20, tagW - 10), height: 13)

        let domainX = tagPill.frame.maxX + 7
        let domainAvailW = max(0, maxTextRight - domainX)
        let domainW = min(ceil(domainLabel.fittingSize.width) + 2, domainAvailW)
        domainLabel.isHidden = domainAvailW < 40
        domainLabel.frame = NSRect(x: domainX, y: 9.5, width: domainW, height: 14)

        subtitleLabel.frame = NSRect(x: textX, y: 28, width: availW, height: 15)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
        updateLayer()
    }

    override func updateLayer() {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let warmAmber = NSColor(calibratedRed: 0.92, green: 0.52, blue: 0.05, alpha: 1.0)
        let warmText = dark
            ? NSColor(calibratedRed: 0.99, green: 0.77, blue: 0.25, alpha: 1.0)
            : NSColor(calibratedRed: 0.74, green: 0.39, blue: 0.02, alpha: 1.0)
        layer?.backgroundColor = warmAmber.withAlphaComponent(dark ? 0.19 : 0.115).cgColor
        layer?.borderWidth = 1.05
        layer?.borderColor = warmAmber.withAlphaComponent(dark ? 0.46 : 0.36).cgColor

        iconPlate.layer?.backgroundColor = NSColor(calibratedRed: 0.93, green: 0.50, blue: 0.06, alpha: 1.0).cgColor
        iconPlate.layer?.borderWidth = 0.65
        iconPlate.layer?.borderColor = NSColor.white.withAlphaComponent(dark ? 0.24 : 0.42).cgColor

        tagPill.layer?.backgroundColor = warmAmber.withAlphaComponent(dark ? 0.20 : 0.14).cgColor
        tagPill.layer?.borderWidth = 0.65
        tagPill.layer?.borderColor = warmAmber.withAlphaComponent(dark ? 0.42 : 0.34).cgColor
        tagLabel.textColor = warmText
        domainLabel.textColor = warmText

        ctaPill.layer?.backgroundColor = NSColor(calibratedRed: dark ? 0.87 : 0.90, green: dark ? 0.49 : 0.51, blue: dark ? 0.03 : 0.04, alpha: 1.0).cgColor
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { hot = true }
    override func mouseExited(with event: NSEvent) { hot = false }

    private func updateFeedback() {
        let pressed = isEnabled && isHighlighted
        let tint = pressed
            ? NSColor.systemOrange.withAlphaComponent(0.18)
            : NSColor.systemOrange.withAlphaComponent(hot ? 0.08 : 0)
        GlassMotion.shade(shading, color: tint, pressed: pressed)
        if let layer { GlassMotion.feedback(layer, scale: pressed ? 0.982 : (hot ? 1.008 : 1)) }
    }
}
