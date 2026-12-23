import AppKit
import Carbon.HIToolbox

/// One buffer per IMK client. Only commands and explicitly started formulas
/// are marked. Ordinary typing is left to the host application's keyboard layout.
@MainActor
final class InputComposition {
    struct Edit {
        var commit: String?
        var mark: String?
        var handled = true
    }

    struct Choices {
        let span: CommandSpan
        let hints: [SymbolHint]
        var index = 0
        var navigated = false
        var selected: SymbolHint { hints[index] }
        var needsCompletion: Bool { navigated || selected.needsArgument || !selected.accepts(span.prefix) }

        mutating func move(_ step: Int) {
            index = (index + step + hints.count) % hints.count
            navigated = true
        }
    }

    private static let inputLimit = 512
    private let loadEngine: () -> MathEngine
    private var engine: MathEngine?
    private(set) var original = ""
    private(set) var marked = ""
    private(set) var choices: Choices?
    private var isFormula: Bool { original.first == "$" }
    private var command: String { "\\" + original.dropFirst() }
    private var looksLikePrice: Bool {
        let body = original.dropFirst()
        return body.first?.isNumber == true && body.allSatisfy { $0.isNumber || "., ".contains($0) }
    }

    static func isTrigger(_ text: String) -> Bool {
        text == "\\" || text == "₩" || text == "＼" || text == "$"
    }

    init(loadEngine: @escaping () -> MathEngine) {
        self.loadEngine = loadEngine
    }

    private func rendered(_ input: String) -> String? {
        guard let result = engine?.convert(input), result.canCommit else { return nil }
        return result.text
    }

    private func matchingChoices() -> Choices? {
        let caret = NSRange(location: original.utf16.count, length: 0)
        guard let engine, let span = CommandSpan.find(in: original, selection: caret) else { return nil }
        // App search also includes substring hits and literal escapes such as \n.
        let prefix = span.prefix.lowercased()
        let hints = Array(engine.matching(span.prefix).lazy.filter {
            $0.name.count > 2 && $0.name.lowercased().hasPrefix(prefix)
        }.prefix(5))
        return hints.isEmpty ? nil : Choices(span: span, hints: hints)
    }

    private func preview() -> Edit {
        choices = matchingChoices()
        if isFormula {
            let body = String(original.dropFirst())
            marked = looksLikePrice ? original : "$" + (rendered(body) ?? body)
        } else {
            // The parser interprets \n, \t, etc. as roman letters. Leave
            // these common literal escape sequences untouched in English.
            marked = original.count > 2 ? rendered(command) ?? original : original
        }
        return Edit(mark: marked)
    }

    func finish(literal: Bool = false, handled: Bool = false) -> Edit {
        guard !original.isEmpty else { return Edit(handled: false) }
        let value = literal || isFormula ? original : marked
        original = ""
        marked = ""
        choices = nil
        engine = nil
        return Edit(commit: value, handled: handled)
    }

    private func begin(_ text: String, after commit: String? = nil) -> Edit {
        guard Self.isTrigger(text) else {
            return Edit(commit: commit, handled: false)
        }
        original = text
        marked = text
        engine = loadEngine()
        choices = matchingChoices()
        return Edit(commit: commit, mark: text)
    }

    func acceptChoice(at index: Int? = nil) -> Edit {
        guard let choices else { return Edit(handled: false) }
        let hint = choices.hints[index ?? choices.index]
        let standalone = choices.span.range.location == 0 && !hint.needsArgument
        // In a formula, separate the completed control word from the next letter.
        let suffix = hint.needsArgument ? "{" : (standalone ? "" : " ")
        let next = (original as NSString).replacingCharacters(in: choices.span.range, with: hint.name + suffix)
        guard next.utf16.count <= Self.inputLimit else { return finish(literal: true, handled: true) }
        original = next
        if standalone {
            marked = rendered(next) ?? next
            return finish(handled: true)
        }
        return preview()
    }

    private func commitFormula(closing: String) -> Edit {
        let result = rendered(String(original.dropFirst())) ?? original + closing
        _ = finish()
        return Edit(commit: result)
    }

    func input(_ text: String, key: Int, flags: NSEvent.ModifierFlags, canChoose: Bool = true) -> Edit {
        // Physical arrow keys also carry .function and .numericPad.
        if canChoose, choices != nil, key == kVK_UpArrow || key == kVK_DownArrow,
           flags.isDisjoint(with: [.shift, .command, .control, .option]) {
            choices?.move(key == kVK_DownArrow ? 1 : -1)
            return Edit()
        }
        // Don't swallow shortcuts, dead keys, navigation or multi-character input.
        guard flags.isDisjoint(with: [.command, .control, .option]),
              !flags.contains(.function) || key == kVK_ANSI_KeypadEnter else {
            return finish()
        }
        if !original.isEmpty {
            switch key {
            case kVK_Escape:
                return finish(literal: true, handled: true)
            case kVK_Delete:
                if original.count == 1 {
                    _ = finish()
                    // Empty insertions can be ignored while the client still has marked text.
                    return Edit(mark: "")
                }
                original.removeLast()
                return preview()
            case kVK_Tab, kVK_Return, kVK_ANSI_KeypadEnter:
                if flags.contains(.shift) { return finish() }
                // An exact control word at the end of a formula is ready to commit.
                if canChoose, let choices, !isFormula || key == kVK_Tab || choices.needsCompletion {
                    return acceptChoice()
                }
                if isFormula && key != kVK_Tab && original.count > 1 && !looksLikePrice {
                    return commitFormula(closing: "")
                }
                return finish(handled: !isFormula && marked != original)
            default:
                break
            }
        }
        guard text.count == 1, let char = text.first,
              text.rangeOfCharacter(from: .controlCharacters) == nil else { return finish() }
        guard !original.isEmpty else { return begin(text) }
        // Bound the work per keystroke even if a delimiter is never closed.
        guard original.utf16.count + text.utf16.count <= Self.inputLimit else { return finish(literal: true) }

        if isFormula {
            // Keep "$200 and $300" literal without blocking "$2 + 3$".
            if original.hasSuffix(" "), looksLikePrice, char.isLetter || char == "$" {
                return begin(text, after: finish().commit)
            }
            if char == "$", original.reversed().prefix(while: { $0 == "\\" }).count.isMultiple(of: 2) {
                return commitFormula(closing: text)
            }
            original += text
            return preview()
        }

        if original == "\\", text == "\\" || text == "$" {
            _ = finish()
            return Edit(commit: "\\" + text)
        }
        if !original.contains("{") {
            if char.isASCII && (char.isLetter || char.isNumber) || (char == "*" && command == "\\frac") {
                original += text
                return preview()
            }
            if char == "{", let hint = engine?.matching(command).first, hint.accepts(command),
               hint.needsArgument || hint.name == "\\LaTeX" || hint.name == "\\TeX" {
                original += text
                return preview()
            }
        } else if !original.hasSuffix("}") || char == "{" ||
                    original.filter({ $0 == "{" }).count > original.filter({ $0 == "}" }).count {
            original += text
            return preview()
        }
        // Keep exact matches marked until a boundary: \in may become \int or \infty.
        // Consume only a successful command's separator; punctuation passes through.
        if char == " " && marked != original { return finish(handled: true) }
        return begin(text, after: finish().commit)
    }
}
