import AppKit

@main
struct PaletteTests {
    // Template metadata alone doesn't guarantee that the SVG was tinted.
    @MainActor private static func checkWordmark(_ view: NSImageView, dark: Bool) {
        let bitmap = view.bitmapImageRepForCachingDisplay(in:view.bounds)!
        view.cacheDisplay(in:view.bounds, to:bitmap)
        var count = 0
        var brightness: CGFloat = 0
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide {
                guard let c = bitmap.colorAt(x:x, y:y)?.usingColorSpace(.sRGB),
                      c.alphaComponent > 0.45 else { continue }
                count += 1
                brightness += (c.redComponent + c.greenComponent + c.blueComponent) / 3
            }
        }
        precondition(count > bitmap.pixelsWide * bitmap.pixelsHigh / 30, "LaTeX wordmark missing")
        let mean = brightness / CGFloat(count)
        precondition(dark ? mean > 0.8 : mean < 0.2, "Low-contrast LaTeX wordmark in \(view.effectiveAppearance.name.rawValue)")
    }

    // Render only this app's content tree; no desktop capture, event posting or clipboard use.
    @MainActor static func main() {
        _ = NSApplication.shared
        MathEngine.shared = MathEngine()
        let resources = URL(fileURLWithPath:CommandLine.arguments[1]).deletingLastPathComponent()
        var copies = [String]()
        let palette = Palette(logoURL:resources.appendingPathComponent("LaTeX.svg"), copyText: { value in
            copies.append(value)
            return copies.count
        })
        let window = palette.panel
        precondition(!window.isRestorable)
        // An explicit Open intent arriving before launch finishes is consumed once.
        TeXwingBridge.showPanel()
        var opens = 0
        TeXwingBridge.installPanelHandler { opens += 1 }
        TeXwingBridge.installPanelHandler { opens += 1 }
        precondition(opens == 1)
        let menu = TeXwingApplication().makeMenu()
        precondition(menu.items.filter { !$0.isSeparatorItem }.map(\.title) == ["설정…","종료"])
        precondition(!window.isOpaque && window.backgroundColor.alphaComponent == 0)
        let host = window.contentView!
        let glass = host.subviews.compactMap { $0 as? NSGlassEffectView }.first!
        precondition(glass.style == .regular && glass.cornerRadius == PaletteMetrics.radius)
        precondition(host.layer?.masksToBounds == true && host.layer?.cornerRadius == glass.cornerRadius)
        precondition(host.layer?.borderWidth == 0 && palette.input.font?.pointSize == PaletteMetrics.inputFont)
        let header = glass.contentView!.subviews
        let wordmark = header.compactMap { $0 as? NSImageView }.first!
        precondition(wordmark.image?.isValid == true && wordmark.image?.isTemplate == true)
        precondition(wordmark.frame.maxX < palette.input.frame.minX)
        precondition(header.compactMap { $0 as? PaletteButton }.map(\.toolTip) == ["메뉴"])
        let preview = header.compactMap { $0 as? PaletteContent }.first!
        let output = preview.subviews.compactMap { $0 as? NSTextField }.first!
        let copy = preview.subviews.compactMap { $0 as? PaletteButton }.first!
        let list = header.compactMap { $0 as? NSScrollView }.first!
        func type(_ source: String) {
            palette.input.stringValue = source
            palette.controlTextDidChange(Notification(name:NSControl.textDidChangeNotification, object:palette.input))
            host.layoutSubtreeIfNeeded()
        }
        func enter(_ code:UInt16 = 36, flags:NSEvent.ModifierFlags = []) {
            let event = NSEvent.keyEvent(with:.keyDown, location:.zero, modifierFlags:flags, timestamp:0,
                                         windowNumber:0, context:nil, characters:"\r", charactersIgnoringModifiers:"\r",
                                         isARepeat:false, keyCode:code)!
            precondition(window.onKey?(event) == true)
        }
        let logos = ["\\LaTeX", "\\Latex", "\\latex", "\\LaTeX{}", "\\Latex{}", "\\latex{}"]
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            window.appearance = NSAppearance(named:appearance)
            host.layoutSubtreeIfNeeded()
            checkWordmark(wordmark, dark:appearance == .darkAqua)
            copies.removeAll()
            type("A_x")
            let normalHeight = window.frame.height
            precondition(copy.isEnabled && output.isSelectable)

            // A submit may arrive before the text-change notification.
            palette.input.stringValue = "A_f}"
            enter()
            let state = header.compactMap { $0 as? NSTextField }.first { !$0.isHidden && $0.textColor == .systemRed }!
            let mixed = MathEngine.shared.convert("A_f}")
            precondition(mixed.diagnostics.map(\.severity) == [.error, .warning])
            precondition(state.stringValue == mixed.diagnosticSummary)
            precondition(state.maximumNumberOfLines == 1 && state.frame.minY >= preview.frame.maxY)
            precondition(!copy.isEnabled && !output.isSelectable && window.frame.height > normalHeight)
            enter(76)
            enter(flags:.command)
            _ = copy.sendAction(copy.action, to:copy.target)
            precondition(copies.isEmpty)

            type("x_{")
            precondition(state.isHidden && window.frame.height == normalHeight && !copy.isEnabled)
            enter()
            precondition(copies.isEmpty && !state.isHidden && state.textColor == .systemRed)
            precondition(state.stringValue == MathEngine.shared.convert("x_{").incompleteMessage)

            type("\\al")
            precondition(output.stringValue == "\\al" && !list.isHidden && state.isHidden && !copy.isEnabled)
            type("A_f+\\in")
            precondition(!state.isHidden && !list.isHidden && state.frame.maxY <= list.frame.minY)
            type("A_f+B_{dfg}")
            let warning = MathEngine.shared.convert("A_f+B_{dfg}")
            precondition(warning.diagnostics.count >= 2 && state.stringValue == warning.diagnosticSummary)
            precondition(state.toolTip == warning.diagnostics.map(\.message).joined(separator:"\n"))
            precondition(!state.isHidden && state.textColor == .systemOrange && copy.isEnabled && output.isSelectable)
            enter()
            precondition(copy.sendAction(copy.action, to:copy.target))
            precondition(copies == [warning.text, warning.text])
            type("A_x")
            precondition(state.isHidden && state.toolTip == nil && window.frame.height == normalHeight)

            for source in ["", "f(x)", "f(x) \\in", "\\frac{1}{2}", "\\", "x^{2", "A_f", "A_{x}}"] + logos + [""] {
                type(source)
                if logos.contains(source) {
                    precondition(output.stringValue == "𝐿ᴬ𝑇ᴇ𝑋")
                    precondition(header.compactMap { $0 as? NSTextField }.allSatisfy { $0 === palette.input || $0.isHidden || $0.textColor != .systemOrange })
                }
                precondition(glass.frame == host.bounds && glass.contentView?.bounds.size == host.bounds.size)
                let bitmap = host.bitmapImageRepForCachingDisplay(in:host.bounds)!
                host.cacheDisplay(in:host.bounds, to:bitmap)
                let w = bitmap.pixelsWide, h = bitmap.pixelsHigh
                let scale = max(1, w / Int(PaletteMetrics.width))
                precondition(bitmap.hasAlpha)
                var maxAlpha: CGFloat = 0
                // Sample a triangle along both edges, not just the extreme tip.
                for x in 0 ..< 9*scale {
                    for y in 0 ..< (9*scale-x) {
                        for i in [x,w-1-x] {
                            for j in [y,h-1-y] {
                                maxAlpha = max(maxAlpha,bitmap.colorAt(x:i,y:j)!.alphaComponent)
                            }
                        }
                    }
                }
                let rendered = (0..<min(52*scale,h)).contains { y in
                    (10*scale..<min(180*scale,w)).contains { x in
                        (bitmap.colorAt(x:x,y:y)?.alphaComponent ?? 0) > 0.3
                    }
                }
                print("\(appearance.rawValue) \(source) \(w)×\(h) corners max alpha \(maxAlpha), content \(rendered)")
                if maxAlpha != 0 || !rendered { exit(1) }
            }
        }
        window.appearance = NSAppearance(named:.aqua)
        host.layoutSubtreeIfNeeded()
        checkWordmark(wordmark, dark:false)
        print("Palette diagnostics, copy guards, menu, dimensions, light/dark/light wordmark and clear corner pixels passed.")
    }
}
