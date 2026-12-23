import InputMethodKit
import Carbon.HIToolbox

@MainActor
private final class RecordingPanel: CandidateDisplaying {
    var isVisible = false
    var onSelect: ((Int) -> Void)?
    var rows = [String]()
    var location: NSPoint?
    var presentations = 0
    var hides = 0
    var selected = 0
    func prepare(hints: [SymbolHint], selected: Int) -> NSSize {
        precondition((1...5).contains(hints.count) && hints.indices.contains(selected))
        self.selected = selected
        rows = hints.map { "\($0.glyph)   \($0.name)" }
        return NSSize(width: 180, height: hints.count * 30)
    }
    func present(at origin: NSPoint, level: CGWindowLevel) {
        isVisible = true
        location = origin
        presentations += 1
    }
    func hide() {
        if isVisible { hides += 1 }
        isVisible = false
        location = nil
    }
}

private final class TestClient: NSObject, IMKTextInput {
    private(set) var marked = ""
    private(set) var clearedMarks = 0
    var committed = ""
    var id = "app.texwing.test"
    var anchor: NSPoint? = NSPoint(x: 200, y: 350)
    var reads = 0
    func insertText(_ string: Any!, replacementRange: NSRange) {
        let text = string as! String
        precondition(!text.isEmpty, "An empty insertion may leave the previous mark intact")
        marked = ""
        committed += text
    }
    func setMarkedText(_ string: Any!, selectionRange: NSRange, replacementRange: NSRange) {
        marked = string as! String
        if marked.isEmpty { clearedMarks += 1 }
        precondition(selectionRange == NSRange(location: marked.utf16.count, length: 0))
    }
    func selectedRange() -> NSRange { .init() }
    func markedRange() -> NSRange { .init() }
    func attributedSubstring(from range: NSRange) -> NSAttributedString? { nil }
    func length() -> Int { 0 }
    func characterIndex(for point: NSPoint, tracking: IMKLocationToOffsetMappingMode, inMarkedRange: UnsafeMutablePointer<ObjCBool>?) -> Int { NSNotFound }
    func attributes(forCharacterIndex i: Int, lineHeightRectangle: UnsafeMutablePointer<NSRect>?) -> [AnyHashable: Any]? { nil }
    func validAttributesForMarkedText() -> [Any]? { nil }
    func overrideKeyboard(withKeyboardNamed name: String?) {}
    func selectMode(_ id: String?) {}
    func supportsUnicode() -> Bool { true }
    func bundleIdentifier() -> String? { id }
    func windowLevel() -> CGWindowLevel { 0 }
    func supportsProperty(_ property: TSMDocumentPropertyTag) -> Bool { false }
    func uniqueClientIdentifierString() -> String? { id }
    func string(from range: NSRange, actualRange: NSRangePointer?) -> String? { nil }
    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect { .zero }
}

// Exercise the Objective-C IMK callbacks in process. No IMKServer is registered,
// no real client is queried, and no system input source or clipboard is changed.
@main
struct InputMethodTests {
    @MainActor static func main() {
        precondition(NSClassFromString("TeXwingInputController") === TeXwingInputController.self)
        CandidatePlacementTests.run()
        let panel = RecordingPanel()
        var creations = 0
        let client = TestClient()
        let next = TestClient()
        let ime = TeXwingInputController(server: nil, delegate: nil, client: nil)!
        let presenter = CandidatePresenter(makePanel: { creations += 1; return panel },
            placement: { target, _ in
                let c = target as! TestClient
                c.reads += 1
                return c.anchor
            }, currentClient: { [weak ime] in $0 === ime ? client : next })
        ime.presenter = presenter
        func key(_ text: String, _ keyCode: Int, _ flags: NSEvent.ModifierFlags = []) -> Bool {
            ime.inputText(text, key: keyCode, modifiers: Int(flags.rawValue), client: client)
        }
        func type(_ string: String) {
            for char in string {
                let text = String(char)
                if !key(text, char == " " ? kVK_Space : kVK_ANSI_A) { client.committed += text }
            }
        }
        func rows() -> [String] { presenter.visible(to: ime) ? panel.rows : [] }
        func check(_ string: String, _ expected: String, line: UInt = #line) {
            client.committed = ""
            type(string)
            ime.commitComposition(client)
            ime.commitComposition(client)
            precondition(client.marked.isEmpty && client.committed == expected && rows().isEmpty, "case at line \(line)")
        }

        for char in "This is English 123, 한글." {
            precondition(!key(String(char), kVK_ANSI_A))
        }
        precondition(!key("\\", kVK_ANSI_Backslash, .command))
        precondition(!key("$", kVK_ANSI_4, .control))
        precondition(!key("₩", kVK_ANSI_Backslash, .option))
        precondition(!key("\t", kVK_Tab))
        precondition(!key("\r", kVK_Return))
        precondition(!key("", kVK_Delete))
        precondition(!key("\\alpha", kVK_ANSI_Backslash))
        precondition(client.marked.isEmpty && client.committed.isEmpty)
        client.id = "app.texwing.mac"
        check(#"\alpha $x$"#, #"\alpha $x$"#)
        client.id = "app.texwing.test"

        precondition(creations == 0 && client.reads == 0)
        let engine = MathEngine.forInputMethod()
        let alpha = engine.convert("\\alpha").text
        type("\\in")
        precondition(client.marked == "∈")
        type("t")
        precondition(client.marked == "∫")
        precondition(key("", kVK_Delete) && client.marked == "∈")
        type("fty")
        precondition(client.marked == "∞" && ime.originalString(client).string == "\\infty")
        precondition(key(" ", kVK_Space) && client.committed.hasSuffix("∞"))
        type("\\al")
        precondition(key("\t", kVK_Tab) && client.committed.hasSuffix(alpha))
        type("\\alpha")
        precondition(key("\r", kVK_Return) && client.committed.hasSuffix(alpha))
        type("\\in")
        precondition(key("", kVK_Escape) && client.committed.hasSuffix("\\in"))
        for trigger in ["$", "\\", "₩", "＼"] {
            for (prefix, typeThenEraseBody) in [("", false), ("a", false), ("𝑥 ", false), ("𝑥 ", true)] {
                client.committed = prefix
                let cleared = client.clearedMarks
                precondition(key(trigger, trigger == "$" ? kVK_ANSI_4 : kVK_ANSI_Backslash, trigger == "$" ? .shift : []))
                if typeThenEraseBody {
                    type("x")
                    precondition(key("", kVK_Delete) && client.marked == trigger)
                }
                precondition(key("\u{7f}", kVK_Delete))
                precondition(client.marked.isEmpty && rows().isEmpty && ime.originalString(client).string.isEmpty)
                ime.commitComposition(client)
                precondition(!key("", kVK_Delete))
                precondition(client.clearedMarks == cleared + 1 && client.committed == prefix)
            }
        }
        type("\\alpha")
        precondition(!key("c", kVK_ANSI_C, .command) && client.committed.hasSuffix(alpha))
        type("\\in")
        precondition(!key("", kVK_LeftArrow, .function) && client.committed.hasSuffix("∈"))
        type("$f")
        precondition(client.marked == "$" + engine.convert("f").text)
        precondition(key("", kVK_Escape) && client.committed.hasSuffix("$f"))
        type("\\fr")
        precondition(key("\t", kVK_Tab) && client.marked == "\\frac{")
        type("1}{2} ")
        precondition(client.committed.hasSuffix(engine.convert("\\frac{1}{2}").text))

        client.committed = ""
        type("\\")
        precondition(rows().count == 5 && rows()[0].contains("∈") && rows()[0].hasSuffix("\\in"))
        type("in")
        precondition(rows().count == 5 && rows()[1].hasSuffix("\\int"))
        precondition(key("", kVK_DownArrow, [.function, .numericPad]))
        precondition(key("\r", kVK_Return) && client.committed == "∫" && rows().isEmpty)
        precondition(!key("", kVK_UpArrow, .function))
        type("₩al")
        precondition(rows().allSatisfy { $0.lowercased().contains("\\al") })
        precondition(key("", kVK_DownArrow) && key("", kVK_UpArrow, .function))
        precondition(key("\t", kVK_Tab) && client.committed == "∫" + alpha)
        type("\\in")
        precondition(key("", kVK_DownArrow))
        type("ft")
        precondition(key("\r", kVK_Return) && client.committed.hasSuffix("∞"))
        type("\\al")
        precondition(key("\r", kVK_Return) && client.committed.hasSuffix(alpha))
        type("\\in")
        precondition(panel.rows[2].hasSuffix("\\infty"))
        panel.onSelect?(2)
        precondition(rows().isEmpty && client.committed.hasSuffix("∞"))
        type("\\in")
        precondition(key("", kVK_Escape) && rows().isEmpty && client.committed.hasSuffix("\\in"))

        for enter in [kVK_Return, kVK_ANSI_KeypadEnter] {
            client.committed = ""
            type("$x_2")
            precondition(key("\r", enter) && client.committed == engine.convert("x_2").text)
            precondition(client.marked.isEmpty && rows().isEmpty && !key("\r", enter))
            type("$x \\in")
            precondition(key("\r", enter) && client.committed.hasSuffix(engine.convert("x \\in").text))
            type("$x_{")
            precondition(key("\r", enter) && client.committed.hasSuffix("$x_{"))
            type("$200")
            precondition(!key("\r", enter) && client.committed.hasSuffix("$200"))
        }
        type("$x \\al")
        precondition(key("\r", kVK_Return) && rows().isEmpty && !client.marked.isEmpty)
        precondition(key("\r", kVK_Return) && client.committed.hasSuffix(engine.convert("x \\alpha").text))
        type("$x \\in")
        precondition(key("\t", kVK_Tab) && rows().isEmpty)
        type("A$")
        precondition(client.committed.hasSuffix(engine.convert("x \\in A").text))
        type("$x \\in")
        precondition(key("", kVK_DownArrow, .function) && key("\r", kVK_Return))
        precondition(rows().isEmpty && !client.marked.isEmpty)
        type("f$")
        precondition(client.committed.hasSuffix(engine.convert("x \\int f").text))
        type("$\\fr")
        precondition(key("\r", kVK_Return) && ime.originalString(client).string == "$\\frac{")
        type("1}{2}")
        precondition(key("\r", kVK_Return) && client.committed.hasSuffix(engine.convert("\\frac{1}{2}").text))
        type("$x")
        precondition(!key("\t", kVK_Tab) && client.committed.hasSuffix("$x"))
        type("$x")
        precondition(!key("\r", kVK_Return, .shift) && client.committed.hasSuffix("$x"))
        type("\\in")
        precondition(!key("", kVK_UpArrow, [.shift, .function]) && rows().isEmpty)
        type("$\\alpha")
        precondition(key("\r", kVK_ANSI_KeypadEnter, [.numericPad, .function]) && client.committed.hasSuffix(alpha))
        type("$A_f+\\unknown")
        precondition(rows().isEmpty && key("\r", kVK_Return) && client.committed.hasSuffix("$A_f+\\unknown"))
        for source in ["A_f", "A_{dfg}"] {
            let warning = engine.convert(source)
            precondition(warning.canCommit && warning.diagnostics.first?.severity == .warning)
            check("$" + source + "$", warning.text)
            client.committed = ""
            type("$" + source)
            precondition(client.marked == "$" + warning.text)
            precondition(key("\r", kVK_Return) && client.committed == warning.text)
        }

        check("before \\alpha after", "before " + alpha + "after")
        check("\\alpha,\\in!\\int.", alpha + ",∈!∫.")
        check("\\in\\infty ", "∈∞")
        check("₩alpha ", alpha)
        check("＼in ", "∈")
        check("\\mathbb{R} ", "ℝ")
        check("\\Latex{}.", "𝐿ᴬ𝑇ᴇ𝑋.")
        check("\\sqrt{\\frac{1}{2}}.", engine.convert("\\sqrt{\\frac{1}{2}}").text + ".")
        check("$x \\in A$.", engine.convert("x \\in A").text + ".")
        check("$2 + 3$", engine.convert("2 + 3").text)
        check("$\\lnot(A \\lor B)$", engine.convert("\\lnot(A \\lor B)").text)
        for literal in ["$200 and $300", "$1,200.50 USD", "$f(x)", "$\\unknown$", "$\\sqrt{a$",
                        "\\alphaSuffix ", "\\unknown ", "\\mathbb{", "\\n\\t", "\\\\alpha ",
                        "\\$5 and \\$6", "$$", "\\", "$", "$" + String(repeating: "x", count: 513)] {
            check(literal, literal)
        }

        // The idle path must not initialize the engine or keep a second client's text.
        var starts = 0
        let other = InputComposition { starts += 1; return engine }
        for _ in 0..<1000 { precondition(!other.input("x", key: kVK_ANSI_X, flags: []).handled) }
        precondition(starts == 0 && other.original.isEmpty)
        _ = other.input("\\", key: kVK_ANSI_Backslash, flags: [])
        precondition(starts == 1 && client.marked.isEmpty)

        var exercised = 0
        for hint in engine.commands where !hint.needsArgument && hint.name.count > 2 {
            let result = engine.convert(hint.name)
            if result.canCommit {
                check(hint.name + " ", result.text)
                exercised += 1
            }
        }
        precondition(exercised > 750)
        client.committed = ""
        type("\\in")
        ime.deactivateServer(client)
        precondition(client.committed == "∈" && client.marked.isEmpty && rows().isEmpty)
        type("$f(x)")
        ime.deactivateServer(client)
        precondition(client.committed == "∈$f(x)" && client.marked.isEmpty)
        // Interleaved IMK clients share only the window, never composition or input.
        next.anchor = NSPoint(x: -1300, y: 370)
        let second = TeXwingInputController(server: nil, delegate: nil, client: nil)!
        second.presenter = presenter
        ime.activateServer(client)
        type("\\al")
        precondition(panel.location == client.anchor)
        let staleClick = panel.onSelect
        second.activateServer(next)
        precondition(!panel.isVisible)
        precondition(second.inputText("\\", key:kVK_ANSI_Backslash, modifiers:0, client:next))
        precondition(presenter.visible(to: second) && panel.location == next.anchor)
        staleClick?(1)
        ime.deactivateServer(client)
        precondition(panel.location == next.anchor && next.committed.isEmpty && next.marked == "\\")
        precondition(second.inputText("i", key:kVK_ANSI_I, modifiers:0, client:next))
        let oldFrame = panel.location
        next.anchor = nil
        precondition(second.inputText("n", key:kVK_ANSI_N, modifiers:0, client:next))
        precondition(panel.isVisible && panel.location == oldFrame && !presenter.visible(to: second))
        panel.onSelect?(2)
        precondition(next.committed.isEmpty)
        precondition(!second.inputText("", key:kVK_DownArrow, modifiers:0, client:next))
        precondition(next.committed == "∈" && !panel.isVisible && panel.location == nil)
        next.anchor = NSPoint(x: 155, y: 445)
        for _ in 0..<150 {
            second.activateServer(next)
            precondition(second.inputText("\\", key:kVK_ANSI_Backslash, modifiers:0, client:next))
            precondition(panel.location == next.anchor)
            second.deactivateServer(next)
            precondition(!panel.isVisible && panel.onSelect == nil)
        }
        second.activateServer(next)
        precondition(second.inputText("\\", key:kVK_ANSI_Backslash, modifiers:0, client:next))
        second.inputControllerWillClose()
        precondition(!panel.isVisible && creations == 1 && panel.onSelect == nil)
        // A host may not publish its new caret until IMK returns to the run loop.
        // Old delayed callbacks must never resurrect a dismissed popup.
        ime.activateServer(client)
        client.anchor = nil
        type("\\")
        precondition(!panel.isVisible)
        let count = panel.presentations
        client.anchor = NSPoint(x: -130, y: -90)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.12))
        precondition(panel.location == client.anchor && panel.presentations == count + 1)
        type("i")
        let good = panel.location
        client.anchor = nil
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.12))
        precondition(panel.isVisible && panel.location == good)
        precondition(key("", kVK_DownArrow) && panel.isVisible)
        let hides = panel.hides
        type("n")
        precondition(panel.isVisible && panel.location == good)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.055))
        client.anchor = NSPoint(x: 410, y: 125)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.12))
        precondition(panel.location == client.anchor && panel.hides == hides && presenter.visible(to: ime))
        // Losing the caret indefinitely must hide even during rapid typing.
        client.anchor = nil
        type("f")
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.075))
        precondition(panel.isVisible && panel.hides == hides)
        type("t")
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.085))
        precondition(!panel.isVisible && panel.hides == hides + 1)
        ime.deactivateServer(client)
        client.anchor = NSPoint(x: 390, y: 120)
        type("\\in")
        precondition(panel.isVisible)
        client.anchor = nil
        type("f")
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.055))
        client.anchor = NSPoint(x: 430, y: 125)
        ime.deactivateServer(client)
        let dismissed = panel.presentations
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.10))
        precondition(!panel.isVisible && panel.presentations == dismissed)
        print("Candidate handoff, transient caret loss, delayed refresh, stale clicks, unknown caret, repeated deactivation and close passed.")
        print("IMK callbacks, \(exercised) commands, candidate navigation, formula commits and literal fallback passed.")
    }
}
