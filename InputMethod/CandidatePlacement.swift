import InputMethodKit

@MainActor
enum CandidatePlacement {
    struct Display {
        let frame: NSRect
        let visibleFrame: NSRect
    }

    // Resolve against the active client on every update. IMK and NSScreen
    // already use global AppKit points, including negative display origins.
    static func origin(for client: IMKTextInput, size: NSSize) -> NSPoint? {
        origin(size: size, displays: NSScreen.screens.map { Display(frame: $0.frame, visibleFrame: $0.visibleFrame) },
               marked: client.markedRange(), selection: { client.selectedRange() },
               // Some clients supply a valid screen rect without an actualRange.
               firstRect: { client.firstRect(forCharacterRange: $0, actualRange: nil) },
               lineRect: { offset in
                   var line = NSRect.zero
                   _ = client.attributes(forCharacterIndex: offset, lineHeightRectangle: &line)
                   return line
               })
    }

    private static func endOfRange(_ range: NSRange) -> Int? {
        guard range.location >= 0, range.length >= 0,
              range.length < NSNotFound - range.location else { return nil }
        return range.location + range.length
    }

    static func origin(size: NSSize, displays: [Display], marked: NSRange, selection: () -> NSRange,
                       firstRect: (NSRange) -> NSRect, lineRect: (Int) -> NSRect) -> NSPoint? {
        // TeXwing places the insertion point at the end of its marked text.
        // firstRect takes an absolute document index. The legacy IMK API takes
        // an index relative to the inline session, or zero without a mark.
        let markedEnd = marked.length > 0 ? endOfRange(marked) : nil
        func place(_ rect: NSRect) -> NSPoint? {
            origin(caret: rect, size: size, displays: displays)
        }
        if let markedEnd, let point = place(firstRect(NSRange(location: markedEnd, length: 0))) {
            return point
        }
        if let selected = endOfRange(selection()), selected != markedEnd,
           let point = place(firstRect(NSRange(location: selected, length: 0))) {
            return point
        }
        // Asking for character n in an n-character mark is out of bounds.
        // Use the start of this inline session, then its nonempty document
        // range for editors that cannot measure a zero-width insertion.
        if let point = place(lineRect(0)) { return point }
        if markedEnd != nil { return place(firstRect(marked)) }
        return nil
    }

    static func origin(caret: NSRect, size: NSSize, displays: [Display]) -> NSPoint? {
        // A valid insertion rect may be zero-width. Some clients return a
        // negative width for right-to-left text, so keep its original x.
        guard caret.origin.x.isFinite, caret.origin.y.isFinite, caret.size.width.isFinite,
              caret.size.height.isFinite, caret.size.height > 0,
              size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else { return nil }
        // During layout a zero-origin placeholder can reach IMK as either
        // (0, 0) or (0, lineHeight). Filter both before choosing a display.
        // Either coordinate on its own can legitimately be zero.
        if abs(caret.origin.x) <= 1,
           abs(caret.origin.y) <= 1 || abs(caret.origin.y - caret.height) <= 1 { return nil }
        let anchor = NSPoint(x: caret.origin.x, y: caret.midY)
        guard let screen = displays.first(where: { $0.frame.contains(anchor) }) else { return nil }
        let bounds = screen.visibleFrame
        guard size.width <= bounds.width, size.height <= bounds.height else { return nil }
        let x = min(max(anchor.x, bounds.minX), bounds.maxX - size.width)
        let gap: CGFloat = 4
        let below = caret.minY - gap - size.height
        let above = caret.maxY + gap
        if below >= bounds.minY && below + size.height <= bounds.maxY {
            return NSPoint(x: x, y: below)
        }
        if above >= bounds.minY && above + size.height <= bounds.maxY {
            return NSPoint(x: x, y: above)
        }
        return nil
    }
}
