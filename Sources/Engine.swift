import Foundation

struct SymbolHint {
    let name: String
    let insert: String
    let glyph: String
    let detail: String
    let rank: Int

    var needsArgument: Bool { insert.contains("{}") }
    var isSymbol: Bool { !needsArgument && !glyph.isEmpty && glyph.count <= 6 && !glyph.contains(" ") }

    func accepts(_ command: String) -> Bool {
        name == command || (name == "\\LaTeX" && (command == "\\Latex" || command == "\\latex"))
    }
}

struct CommandSpan {
    let range: NSRange
    let prefix: String

    // AppKit expresses cursor positions in UTF-16, including after non-BMP math glyphs.
    static func find(in text: String, selection: NSRange) -> CommandSpan? {
        let ns = text as NSString
        guard selection.length == 0, selection.location > 0, selection.location <= ns.length else { return nil }
        func letter(_ c: unichar) -> Bool { (65...90).contains(c) || (97...122).contains(c) || (48...57).contains(c) }
        var start = selection.location
        while start > 0 && letter(ns.character(at: start - 1)) { start -= 1 }
        guard start > 0 && [92,8361,65340].contains(ns.character(at: start - 1)) else { return nil }
        start -= 1
        var escapes = start
        while escapes > 0 && ns.character(at: escapes-1) == 92 { escapes -= 1 }
        guard (start-escapes).isMultiple(of: 2) else { return nil }
        var end = selection.location
        while end < ns.length && letter(ns.character(at: end)) { end += 1 }
        return CommandSpan(range: NSRange(location: start, length: end-start),
                           prefix: "\\" + ns.substring(with: NSRange(location: start+1, length: selection.location-start-1)))
    }

    static func replacement(_ hint: SymbolHint, in text: String, range: NSRange) -> (string: String, cursor: Int) {
        let ns = text as NSString
        let beforeArgs = NSMaxRange(range) < ns.length && ns.character(at: NSMaxRange(range)) == 123
        let value = beforeArgs ? hint.name : hint.insert
        let arg = (value as NSString).range(of: "{}")
        let offset = arg.location == NSNotFound ? value.utf16.count : arg.location + 1
        return (value, range.location + offset)
    }
}

struct Conversion {
    let text: String
    let warning: String?
    init(_ text: String, _ warning: String? = nil) { self.text = text; self.warning = warning }
}

@MainActor final class MathEngine {
    // Keep the existing preference. With no stored value, math letters are on.
    static var usesMathLetters: Bool {
        get { !UserDefaults.standard.bool(forKey:"romanLetters") }
        set {
            guard newValue != usesMathLetters else { return }
            UserDefaults.standard.set(!newValue, forKey:"romanLetters")
            shared = MathEngine(italic:newValue)
        }
    }
    static var shared = MathEngine(italic:usesMathLetters)

    private let handle: OpaquePointer?
    private let italic: Bool
    let commands: [SymbolHint]
    var engineIssue: String? { handle == nil ? L10n.text("변환 사전을 열 수 없습니다") : nil }

    init(italic: Bool = true) {
        self.italic = italic
        handle = tw_create(italic)
        guard let handle else {
            commands = []
            return
        }
        commands = (0..<tw_count(handle)).map { index in
            let hint = tw_hint(handle, index)
            let name = Self.copy(hint.name)
            let detail = L10n.detail(Self.copy(hint.detail), command: name)
            return SymbolHint(name: name, insert: Self.copy(hint.insert), glyph: Self.copy(hint.glyph),
                              detail: detail, rank: hint.rank)
        }
    }

    deinit { tw_destroy(handle) }

    private static func copy(_ text: TWText) -> String {
        String(decoding: UnsafeBufferPointer(start: text.ptr, count: text.len), as: UTF8.self)
    }

    func matching(_ prefix: String) -> [SymbolHint] {
        guard let handle else { return [] }
        var query = prefix.hasPrefix("\\") ? prefix : "\\" + prefix
        if query == "\\" { return commands }
        return query.withUTF8 { bytes in
            let ids = tw_matching(handle, bytes.baseAddress, bytes.count)
            return UnsafeBufferPointer(start: ids.ptr, count: ids.len).compactMap { id in
                let i = Int(id)
                return commands.indices.contains(i) ? commands[i] : nil
            }
        }
    }

    func convert(_ text: String, italic requested: Bool? = nil) -> Conversion {
        guard let handle else { return Conversion("", engineIssue) }
        guard !text.isEmpty else { return Conversion("") }
        // Explicit overrides are used by callers that preview a different style.
        if let requested, requested != italic {
            return MathEngine(italic: requested).convert(text)
        }
        var input = text
        return input.withUTF8 { bytes in
            let result = tw_convert(handle, bytes.baseAddress, bytes.count)
            defer { tw_release(result) }
            return Conversion(Self.copy(result.text), result.warning.len == 0 ? nil : L10n.text(Self.copy(result.warning)))
        }
    }
}
