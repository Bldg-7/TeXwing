import AppKit

// AppKit coordinates in points. The nested radii follow the inset of each surface.
enum PaletteMetrics {
    static let width: CGFloat = 576
    static let header: CGFloat = 52
    static let radius: CGFloat = 26
    static let margin: CGFloat = 18
    static let inset: CGFloat = 9
    static let logoSize = NSSize(width: 56, height: 24)
    static let inputStart = margin + logoSize.width + 10
    static let rowStart: CGFloat = 64
    static let rowHeight: CGFloat = 50
    static let inputFont: CGFloat = 24
    static let titleFont: CGFloat = 15
    static let subtitleFont: CGFloat = 13
    static let rowRadius = radius - inset
}

enum Ink {
    static let muted = NSColor.secondaryLabelColor
    static let selected = NSColor.labelColor.withAlphaComponent(0.10)
    static let line = NSColor.labelColor.withAlphaComponent(0.12)
    static let chip = NSColor(name: "TeXwingKeycap") { appearance in
        appearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua
            ? .white.withAlphaComponent(0.15) : .white.withAlphaComponent(0.80)
    }
}

func mathFont(_ size: CGFloat) -> NSFont {
    NSFont(name:"STIXTwoMath-Regular", size:size) ?? NSFont(name:"STIXGeneral-Regular", size:size) ?? NSFont.systemFont(ofSize:size)
}

@MainActor func label(_ text:String, _ font:NSFont, color:NSColor = .labelColor) -> NSTextField {
    let t = NSTextField(labelWithString:text)
    t.textColor = color
    t.font = font
    t.lineBreakMode = .byTruncatingTail
    t.maximumNumberOfLines = 1
    return t
}

final class PaletteContent: NSView {
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    var makeMenu: (() -> NSMenu?)?
    override func menu(for event: NSEvent) -> NSMenu? { makeMenu?() }
}

final class Hairline: NSView {
    override func draw(_ dirtyRect: NSRect) {
        Ink.line.setFill()
        bounds.fill()
    }
}

final class CommandRow: NSTableRowView {
    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }
    override func drawSelection(in dirtyRect: NSRect) {
        Ink.selected.setFill()
        let radius = PaletteMetrics.rowRadius
        NSBezierPath(roundedRect:bounds, xRadius:radius, yRadius:radius).fill()
    }
    override var isSelected: Bool {
        didSet {
            for case let cell as CommandCell in subviews { cell.highlighted = isSelected }
        }
    }
}

final class AcceptKey: NSView {
    private let icon = NSImageView()
    override init(frame:NSRect) {
        super.init(frame:frame)
        icon.image = NSImage(systemSymbolName:"arrow.right.to.line",accessibilityDescription:"Tab")
        icon.symbolConfiguration = .init(pointSize:11, weight:.medium)
        icon.contentTintColor = .secondaryLabelColor
        addSubview(icon)
        toolTip = L10n.text("Tab으로 완성")
    }
    required init?(coder:NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        icon.frame = bounds
    }
    override func draw(_ dirtyRect:NSRect) {
        Ink.chip.setFill()
        NSBezierPath(roundedRect:bounds,xRadius:6,yRadius:6).fill()
    }
}

final class CommandCell: NSTableCellView {
    private let glyph = label("", mathFont(26))
    private let command = label("",.systemFont(ofSize:PaletteMetrics.titleFont,weight:.medium))
    private let detail = label("",.systemFont(ofSize:PaletteMetrics.subtitleFont,weight:.regular),color:Ink.muted)
    private let accept = AcceptKey(frame:.zero)
    var highlighted = false { didSet { accept.isHidden = !highlighted } }
    override var isFlipped: Bool { true }
    override init(frame:NSRect) {
        super.init(frame:frame)
        for v in [glyph, command, detail, accept] as [NSView] { addSubview(v) }
        glyph.alignment = .center
        glyph.textColor = .systemIndigo
        setAccessibilityElement(true)
    }
    required init?(coder:NSCoder) { fatalError() }

    func configure(_ hint:SymbolHint) {
        glyph.stringValue = hint.glyph
        glyph.font = mathFont(hint.glyph.count > 4 ? 12 : hint.glyph.count > 2 ? 16 : 26)
        command.stringValue = hint.insert
        detail.stringValue = hint.detail
        detail.isHidden = hint.detail.isEmpty
        toolTip = hint.insert + "   " + hint.glyph
        setAccessibilityLabel([hint.name, hint.glyph, hint.detail].joined(separator:" "))
        needsLayout = true
    }
    override func layout() {
        super.layout()
        let w = bounds.width, mid = bounds.midY
        let left = PaletteMetrics.rowStart - PaletteMetrics.inset - 2
        let gap: CGFloat = 1
        let h = ceil(command.intrinsicContentSize.height)
        let sub = detail.isHidden ? 0 : ceil(detail.intrinsicContentSize.height) + gap
        let y = round(mid - (h+sub)/2)
        let glyphH = ceil(glyph.intrinsicContentSize.height)
        glyph.frame = NSRect(x:2,y:round(mid-glyphH/2),width:44,height:glyphH)
        command.frame = NSRect(x:left,y:y,width:w-left-48,height:h)
        detail.frame = NSRect(x:left,y:y+h+gap,width:w-left-48,height:max(0,sub-gap))
        accept.frame = NSRect(x:w-35,y:mid-10,width:25,height:20)
    }
}

// Don't intercept key events while the input method is composing text.
final class PalettePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    var onKey: ((NSEvent) -> Bool)?
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, (firstResponder as? NSTextView)?.hasMarkedText() != true,
           onKey?(event) == true { return }
        super.sendEvent(event)
    }
}

final class PaletteButton: NSButton {
    private var hovering = false { didSet { needsDisplay = true } }
    private var tracking: NSTrackingArea?
    init(icon:String, size:CGFloat = 17, help:String, target:AnyObject?, action:Selector) {
        super.init(frame:.zero)
        self.target = target
        self.action = action
        title = ""
        image = NSImage(systemSymbolName:icon, accessibilityDescription:help)?
            .withSymbolConfiguration(.init(pointSize:size, weight:.regular))
        imagePosition = .imageOnly
        imageScaling = .scaleProportionallyDown
        contentTintColor = .secondaryLabelColor
        isBordered = false
        setButtonType(.momentaryChange)
        focusRingType = .none
        toolTip = help
        setAccessibilityLabel(help)
    }
    required init?(coder:NSCoder) { fatalError() }
    override var acceptsFirstResponder: Bool { false }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect:.zero,options:[.inVisibleRect,.mouseEnteredAndExited,.activeInKeyWindow],owner:self,userInfo:nil)
        addTrackingArea(area)
        tracking = area
    }
    override func mouseEntered(with event:NSEvent) { hovering = true }
    override func mouseExited(with event:NSEvent) { hovering = false }
    override func draw(_ rect:NSRect) {
        if hovering && isEnabled {
            Ink.selected.setFill()
            NSBezierPath(ovalIn:bounds).fill()
        }
        super.draw(rect)
    }
}
