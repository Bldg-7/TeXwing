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

struct ConversionDiagnostic {
    enum Severity: UInt32 { case warning = 1, error = 2 }

    let code: String
    let severity: Severity
    let range: NSRange
    let message: String

    // Use the original input, not the converted output. Its offsets are UTF-16.
    fileprivate static func message(for code: String, source: NSString, range: NSRange) -> String {
        var token: String {
            var fragment = source.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
            if code == "unsupported_subscript" || code == "unsupported_superscript" {
                if fragment.first == "_" || fragment.first == "^" {
                    fragment = fragment.dropFirst().trimmingCharacters(in: .whitespacesAndNewlines)
                }
                if fragment.hasPrefix("{"), fragment.hasSuffix("}") {
                    fragment = fragment.dropFirst().dropLast().trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
            fragment = fragment.components(separatedBy: .newlines).joined(separator: " ")
            return fragment.count > 18 ? String(fragment.prefix(17)) + "…" : fragment
        }
        switch code {
        case "unclosed_group": return L10n.text("닫는 중괄호가 필요합니다")
        case "unclosed_index": return L10n.text("닫는 대괄호가 필요합니다")
        case "incomplete_command": return L10n.text("명령어를 완성하세요")
        case "unclosed_math": return L10n.text("수식 구분자를 닫아 주세요")
        case "missing_argument", "empty_argument": return L10n.text("인수를 입력하세요")
        case "extra_brace": return L10n.text("닫는 중괄호가 하나 더 있습니다")
        case "too_long": return L10n.text("수식을 8,192자 이내로 줄여 주세요")
        case "too_deep": return L10n.text("중괄호가 너무 깊게 중첩되어 있습니다")
        case "too_complex": return L10n.text("수식이 너무 복잡합니다. 더 짧게 나눠 주세요")
        case "unknown_command": return L10n.format("‘%@’ 명령어를 찾을 수 없습니다", token)
        case "unsupported_subscript": return L10n.format("‘%@’에 해당하는 유니코드 아래첨자가 없어 원문을 유지했습니다", token)
        case "unsupported_superscript": return L10n.format("‘%@’에 해당하는 유니코드 위첨자가 없어 원문을 유지했습니다", token)
        case "unsupported_accent": return L10n.format("‘%@’의 악센트를 유니코드로 표현할 수 없어 원문을 유지했습니다", token)
        case "unsupported_annotation": return L10n.format("‘%@’의 주석을 유니코드로 표현할 수 없어 원문을 유지했습니다", token)
        case "unsupported_style": return L10n.format("‘%@’의 서체를 유니코드로 표현할 수 없어 원문을 유지했습니다", token)
        case "unsupported_character": return L10n.format("‘%@’ 문자를 변환할 수 없어 원문을 유지했습니다", token)
        case "unsupported": return L10n.format("‘%@’ 구문을 지원하지 않아 원문을 유지했습니다", token)
        default: return L10n.text("수식 구문을 확인하세요")
        }
    }
}

struct Conversion {
    let text: String
    let diagnostics: [ConversionDiagnostic]
    let incompleteMessage: String?

    var isComplete: Bool { incompleteMessage == nil }
    var canCommit: Bool { isComplete && !text.isEmpty && diagnostics.first?.severity != .error }

    var diagnosticSummary: String? {
        guard let first = diagnostics.first else { return nil }
        guard diagnostics.count > 1 else { return first.message }
        return first.message + " " + L10n.format("외 %ld건", diagnostics.count - 1)
    }

    init(_ text: String, diagnostics: [ConversionDiagnostic] = [], incompleteMessage: String? = nil) {
        self.text = text
        self.diagnostics = diagnostics.sorted {
            if $0.severity != $1.severity { return $0.severity == .error }
            return $0.range.location < $1.range.location
        }
        self.incompleteMessage = incompleteMessage
    }

    fileprivate static func failure(_ code: String = "invalid", _ message: String? = nil) -> Conversion {
        let issue = ConversionDiagnostic(code: code, severity: .error, range: NSRange(location: 0, length: 0),
                                         message: message ?? L10n.text("수식 구문을 확인하세요"))
        return Conversion("", diagnostics: [issue])
    }
}

@MainActor final class MathEngine {
    #if TEXWING_INPUT_METHOD && !TEST_INPUT_METHOD
    // The IME runs independently. Read the two rendering preferences from the
    // containing app without starting it or communicating any typed text.
    private static let preferences = UserDefaults(suiteName: "app.texwing.mac") ?? .standard
    #else
    private static let preferences = UserDefaults.standard
    #endif

    #if TEXWING_INPUT_METHOD
    static func forInputMethod() -> MathEngine {
        let requested = usesMathLetters
        if shared.italic != requested { shared = MathEngine(italic: requested) }
        return shared
    }
    #endif

    // Keep the existing preference. With no stored value, math letters are on.
    static var usesMathLetters: Bool {
        get { !preferences.bool(forKey:"romanLetters") }
        set {
            guard newValue != usesMathLetters else { return }
            preferences.set(!newValue, forKey:"romanLetters")
            shared = MathEngine(italic:newValue)
        }
    }

    // Spacing affects rendering only. Keep the current engine and its command dictionary.
    static var usesOperatorSpacing: Bool {
        get { preferences.object(forKey: "automaticOperatorSpacing") as? Bool ?? true }
        set { preferences.set(newValue, forKey: "automaticOperatorSpacing") }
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

    private static func copy(_ result: TWConversion, source: String) -> Conversion {
        let text = copy(result.text)
        guard result.count != 0 else { return Conversion(text) }
        guard result.count > 0, let entries = result.diagnostics else { return .failure() }
        let input = source as NSString
        var diagnostics: [ConversionDiagnostic] = []
        var pending: String?
        for item in UnsafeBufferPointer(start: entries, count: result.count) {
            guard item.code.ptr != nil, item.code.len > 0,
                  item.location >= 0, item.location <= input.length,
                  item.length >= 0, item.length <= input.length - item.location else { return .failure() }
            if item.severity == 0 && pending != nil { continue }
            let range = NSRange(location: item.location, length: item.length)
            let code = copy(item.code)
            let message = ConversionDiagnostic.message(for: code, source: input, range: range)
            if item.severity == 0 {
                pending = message
            } else {
                guard let severity = ConversionDiagnostic.Severity(rawValue: item.severity) else { return .failure() }
                diagnostics.append(.init(code: code, severity: severity, range: range, message: message))
            }
        }
        return Conversion(text, diagnostics: diagnostics, incompleteMessage: pending)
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
        guard !text.isEmpty else { return Conversion("") }
        guard let handle else { return .failure("engine_unavailable", engineIssue) }
        // Explicit overrides are used by callers that preview a different style.
        if let requested, requested != italic {
            return MathEngine(italic: requested).convert(text)
        }
        var input = text
        return input.withUTF8 { bytes in
            let result = tw_convert_with_spacing(handle, bytes.baseAddress, bytes.count, Self.usesOperatorSpacing)
            defer { tw_release(result) }
            return Self.copy(result, source: text)
        }
    }
}
