import AppKit

/// Mouse-only surface. The editing app keeps keyboard focus and the controller
/// continues to handle arrows and confirmation through the normal IMK callbacks.
@MainActor
final class CandidatePanel: NSPanel {
    private static let inset: CGFloat = 5
    private static let rowHeight: CGFloat = 30
    private let rows = (0..<5).map { _ in CandidateButton(frame: .zero) }
    private var preparedSize: NSSize = .zero
    var onSelect: ((Int) -> Void)?

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: true)
        becomesKeyOnlyIfNeeded = true
        isReleasedWhenClosed = false
        isRestorable = false
        isExcludedFromWindowsMenu = true
        hidesOnDeactivate = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary, .transient, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true

        let glass = NSGlassEffectView(frame: .zero)
        glass.cornerRadius = 12
        glass.style = .regular
        let list = NSView(frame: .zero)
        glass.contentView = list
        contentView = glass
        for (i, row) in rows.enumerated() {
            row.tag = i
            row.target = self
            row.action = #selector(choose(_:))
            row.isBordered = false
            row.focusRingType = .none
            list.addSubview(row)
        }
    }

    // The caller already fit the complete frame to the caret's screen. AppKit
    // must not constrain it to the window's previous display during a move.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    func prepare(hints: [SymbolHint], selected: Int) -> NSSize {
        let count = min(hints.count, rows.count)
        guard count > 0 else {
            preparedSize = .zero
            hide()
            return .zero
        }
        let inset = Self.inset, height = Self.rowHeight
        let width = hints.prefix(count).reduce(CGFloat(148)) { max($0, CandidateButton.width(for: $1)) }
        preparedSize = NSSize(width: width + 2 * inset, height: CGFloat(count) * height + 2 * inset)
        for (i, row) in rows.enumerated() {
            row.isHidden = i >= count
            guard !row.isHidden else { continue }
            row.frame = NSRect(x: inset, y: inset + CGFloat(count - i - 1) * height,
                               width: width, height: height)
            row.configure(hints[i], selected: i == selected)
        }
        return preparedSize
    }

    func present(at origin: NSPoint, level clientLevel: CGWindowLevel) {
        guard origin.x.isFinite, origin.y.isFinite, preparedSize != .zero else {
            hide()
            return
        }
        // IMK clients may themselves be popovers. Keep candidates above the
        // editor, including when its window is already at menu level.
        let target = max(Level.popUpMenu.rawValue, Int(clientLevel) + 1)
        let newLevel = Level(rawValue: min(target, Level.screenSaver.rawValue - 1))
        if level != newLevel { level = newLevel }
        let newFrame = NSRect(origin: origin, size: preparedSize)
        if frame != newFrame { setFrame(newFrame, display: true, animate: false) }
        if !isVisible || !isOnActiveSpace || !occlusionState.contains(.visible) { orderFrontRegardless() }
    }

    func hide() {
        // A delayed caret query can recover after an initial invalid rect.
        // Do not discard the measured size while the current choices are valid.
        if isVisible { orderOut(nil) }
    }

    @objc private func choose(_ sender: CandidateButton) {
        guard isVisible, !sender.isHidden else { return }
        onSelect?(sender.tag)
    }
}

private final class CandidateButton: NSButton {
    private static let commandFont = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
    private static let commandX: CGFloat = 48
    private var glyph = ""
    private var command = ""
    private var selected = false

    override var needsPanelToBecomeKey: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    static func width(for hint: SymbolHint) -> CGFloat {
        commandX + ceil((hint.name as NSString).size(withAttributes: [.font: commandFont]).width) + 14
    }

    func configure(_ hint: SymbolHint, selected: Bool) {
        glyph = hint.glyph
        command = hint.name
        self.selected = selected
        setAccessibilityLabel("\(command) \(glyph)")
        setAccessibilitySelected(selected)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let active = selected || isHighlighted
        if active {
            NSColor.controlAccentColor.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 7, yRadius: 7).fill()
        }

        func drawText(_ text: String, font: NSFont, x: CGFloat?, color: NSColor) {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font, .foregroundColor: active ? NSColor.alternateSelectedControlTextColor : color
            ]
            let size = (text as NSString).size(withAttributes: attrs)
            let point = NSPoint(x: x ?? round((Self.commandX - size.width) / 2),
                                y: round((bounds.height - size.height) / 2))
            (text as NSString).draw(at: point, withAttributes: attrs)
        }
        let size: CGFloat = glyph.count > 4 ? 10 : glyph.count > 2 ? 13 : 19
        let font = NSFont(name: "STIXTwoMath-Regular", size: size) ?? .systemFont(ofSize: size)
        drawText(glyph, font: font, x: nil, color: .systemIndigo)
        drawText(command, font: Self.commandFont, x: Self.commandX, color: .labelColor)
    }
}
