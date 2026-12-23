import InputMethodKit

@MainActor
enum CandidatePlacementTests {
    static func run() {
        let size = NSSize(width: 220, height: 120)
        let primary = CandidatePlacement.Display(
            frame: NSRect(x: 0, y: 0, width: 1440, height: 900),
            visibleFrame: NSRect(x: 0, y: 60, width: 1440, height: 810))
        let left = CandidatePlacement.Display(
            frame: NSRect(x: -1920, y: -180, width: 1920, height: 1080),
            visibleFrame: NSRect(x: -1860, y: -180, width: 1860, height: 1050))
        let upper = CandidatePlacement.Display(
            frame: NSRect(x: 100, y: 900, width: 1280, height: 800),
            visibleFrame: NSRect(x: 100, y: 900, width: 1280, height: 770))
        let displays = [primary, upper, left]
        func caret(_ x: CGFloat, _ y: CGFloat, width: CGFloat = 0) -> NSRect {
            NSRect(x: x, y: y, width: width, height: 20)
        }
        func point(_ rect: NSRect) -> NSPoint? {
            CandidatePlacement.origin(caret: rect, size: size, displays: displays)
        }
        precondition(point(caret(350, 400)) == NSPoint(x: 350, y: 276))
        precondition(point(caret(1439, 75)) == NSPoint(x: 1220, y: 99))
        precondition(point(caret(-1350, 440)) == NSPoint(x: -1350, y: 316))
        precondition(point(caret(-10, -150)) == NSPoint(x: -220, y: -126))
        precondition(point(caret(-1880, 350)) == NSPoint(x: -1860, y: 226))
        precondition(point(caret(0, 500, width: -1)) == NSPoint(x: 0, y: 376))
        precondition(point(caret(1300, 905)) == NSPoint(x: 1160, y: 929))
        precondition(point(caret(405.5, 1560.5)) == NSPoint(x: 405.5, y: 1436.5))
        for invalid in [NSRect.zero, .null, .infinite, caret(.nan, 100), caret(60, -.infinity),
                        caret(20, 1300), caret(-2500, 300), NSRect(x: 50, y: 50, width: 2, height: -1)] {
            precondition(point(invalid) == nil)
        }
        // The real display can have no bottom inset. In that configuration
        // fitting a spurious origin would otherwise flash above the Dock.
        let full = CandidatePlacement.Display(frame: primary.frame, visibleFrame: primary.frame)
        for rect in [caret(0, 0), caret(1, 1, width: 1), NSRect(x: 0, y: 0, width: 0, height: 1)] {
            precondition(CandidatePlacement.origin(caret: rect, size: size, displays: [full]) == nil)
        }
        for height: CGFloat in [8, 20, 32] {
            let shifted = NSRect(x: 0, y: height, width: 1, height: height)
            precondition(CandidatePlacement.origin(caret: shifted, size: size, displays: [full]) == nil)
        }
        precondition(CandidatePlacement.origin(caret: caret(0, 50), size: size, displays: [full]) != nil)
        precondition(CandidatePlacement.origin(caret: caret(425, 0), size: size, displays: [full]) != nil)
        precondition(CandidatePlacement.origin(caret: caret(2, 2), size: size, displays: [full]) != nil)
        for badSize in [NSSize.zero, NSSize(width: 1500, height: 10), NSSize(width: 100, height: 700)] {
            precondition(CandidatePlacement.origin(caret: caret(220, 400), size: badSize, displays: displays) == nil)
        }
        // Moving between screens or losing the mark must never reuse the last origin.
        let unavailable = NSRange(location: NSNotFound, length: NSNotFound)
        let mark = NSRange(location: 230, length: 5)
        let originThenLine = CandidatePlacement.origin(size: size, displays: [full, left], marked: mark,
            selection: { unavailable }, firstRect: { _ in caret(0, 0, width: 1) },
            lineRect: { _ in caret(-1380, 440) })
        precondition(originThenLine == NSPoint(x: -1380, y: 316))
        let originThenMark = CandidatePlacement.origin(size: size, displays: [full], marked: mark,
            selection: { unavailable }, firstRect: { $0 == mark ? caret(837, 343) : caret(0, 0) },
            lineRect: { _ in caret(0, 20) })
        precondition(originThenMark == NSPoint(x: 837, y: 219))
        let direct = CandidatePlacement.origin(size: size, displays: displays, marked: mark,
            selection: { preconditionFailure("marked text already identifies the caret") },
            firstRect: { precondition($0 == NSRange(location: 235, length: 0)); return caret(-1500, 250) },
            lineRect: { _ in preconditionFailure("redundant fallback") })
        precondition(direct == NSPoint(x: -1500, y: 126))
        let fallback = CandidatePlacement.origin(size: size, displays: displays, marked: mark,
            selection: { unavailable }, firstRect: { _ in caret(-5000, 200) },
            lineRect: { precondition($0 == 0); return caret(400, 510) })
        precondition(fallback == NSPoint(x: 400, y: 386))
        let rejectsInsertion = CandidatePlacement.origin(size: size, displays: displays, marked: mark,
            selection: { NSRange(location: 235, length: 0) },
            firstRect: { $0 == mark ? caret(-1170, 200) : .zero },
            lineRect: { precondition($0 == 0); return .zero })
        precondition(rejectsInsertion == NSPoint(x: -1170, y: 76))
        let staleMark = CandidatePlacement.origin(size: size, displays: displays, marked: mark,
            selection: { NSRange(location: 241, length: 0) },
            firstRect: { $0.location == 241 ? caret(400, 200) : .zero },
            lineRect: { _ in preconditionFailure("selection already resolved") })
        precondition(staleMark == NSPoint(x: 400, y: 76))
        let selection = CandidatePlacement.origin(size: size, displays: displays, marked: unavailable,
            selection: { NSRange(location: 75, length: 0) },
            firstRect: { precondition($0 == NSRange(location: 75, length: 0)); return caret(200, 980) },
            lineRect: { _ in preconditionFailure("redundant fallback") })
        precondition(selection == NSPoint(x: 200, y: 1004))
        for invalid in [unavailable, NSRange(location: 1, length: NSNotFound), NSRange(location: -1, length: 2)] {
            let missing = CandidatePlacement.origin(size: size, displays: displays, marked: invalid,
                selection: { invalid }, firstRect: { _ in preconditionFailure("invalid document range") },
                lineRect: { precondition($0 == 0); return .zero })
            precondition(missing == nil)
        }
        // Check actual AppKit screen frames as well as the synthetic arrangements.
        let screens = NSScreen.screens.map { CandidatePlacement.Display(frame: $0.frame, visibleFrame: $0.visibleFrame) }
        for display in screens {
            let bounds = display.visibleFrame
            guard bounds.width > size.width, bounds.height > 2 * (size.height + 24) else { continue }
            for x in [bounds.minX + 2, bounds.midX, bounds.maxX - 2] {
                for y in [bounds.minY + 2, bounds.midY, bounds.maxY - 22] {
                    let rect = caret(x, y)
                    guard let origin = CandidatePlacement.origin(caret: rect, size: size, displays: screens) else {
                        preconditionFailure("No position for a visible caret")
                    }
                    let panel = NSRect(origin: origin, size: size)
                    precondition(bounds.contains(panel) && (panel.maxY <= rect.minY || panel.minY >= rect.maxY))
                }
            }
        }
        print("Candidate placement passed, including \(screens.count) attached displays, screen edges, IMK offsets and invalid geometry.")
    }
}
