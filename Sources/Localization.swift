import Foundation

enum L10n {
    static func text(_ key: String) -> String {
        Bundle.main.localizedString(forKey: key, value: key, table: "Localizable")
    }

    static func format(_ key: String, _ value: CVarArg) -> String {
        String(format: text(key), locale: Locale.current, arguments: [value])
    }

    static func resultCount(_ count: Int) -> String {
        count == 1 ? text("1개") : format("%ld개", count)
    }

    // Preserve the Rust engine's case-sensitive matches (e.g. \Rightarrow) before
    // trying a lowercase alias (e.g. \Phi). Never use the converted glyph as a key.
    static func detail(_ source: String, command: String) -> String {
        switch source {
        case "": return ""
        case "서식", "간격", "로고": return text(source)
        default: break
        }
        let key = String(command.dropFirst())
        let lower = key.lowercased()
        let fallback = lower == key ? source :
            Bundle.main.localizedString(forKey: lower, value: source, table: "Symbols")
        return Bundle.main.localizedString(forKey: key, value: fallback, table: "Symbols")
    }
}
