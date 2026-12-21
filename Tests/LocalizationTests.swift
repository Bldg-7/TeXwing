import AppKit
import AppIntents

@main
struct LocalizationTests {
    static let samples = [
        "ko": ("설정…", "수식 입력", "원소 관계", "인수를 입력하세요"),
        "en": ("Settings…", "Enter a formula", "Element of", "Enter an argument"),
        "ja": ("設定…", "数式を入力", "要素である", "引数を入力してください"),
        "zh-Hans": ("设置…", "输入公式", "属于", "请输入参数"),
        "zh-Hant": ("設定…", "輸入公式", "屬於", "請輸入引數")
    ]

    static func table(_ name: String, _ lang: String) throws -> [String:String] {
        let file = Bundle.main.resourceURL!.appendingPathComponent("\(lang).lproj/\(name).strings")
        let data = try Data(contentsOf: file)
        return try PropertyListSerialization.propertyList(from: data, format: nil) as! [String:String]
    }

    static func verifyResources() throws {
        let pattern = try NSRegularExpression(pattern: #"%ld|%@|\$\{[^}]+\}|\\|%"#)
        func tokens(_ text: String) -> [String] {
            pattern.matches(in: text, range: NSRange(text.startIndex..., in: text))
                .map { (text as NSString).substring(with: $0.range) }.sorted()
        }
        for name in ["Localizable", "AppShortcuts", "Symbols"] {
            let base = try table(name, "ko")
            for lang in samples.keys {
                let values = try table(name, lang)
                precondition(values.keys == base.keys, "Missing keys in \(lang)/\(name)")
                for (key, value) in values {
                    precondition(!value.isEmpty && tokens(value) == tokens(base[key]!), "\(lang) \(key)")
                    if lang != "ko" {
                        precondition(value.range(of: "[가-힣]", options: .regularExpression) == nil, "\(lang) \(key)")
                    }
                }
            }
        }

        // Check the keys actually emitted by the App Intents metadata processor.
        let file = Bundle.main.resourceURL!.appendingPathComponent("Metadata.appintents/extract.actionsdata")
        let metadata = try JSONSerialization.jsonObject(with: Data(contentsOf: file))
        let strings = try table("Localizable", "ko")
        let phrases = try table("AppShortcuts", "ko")
        var found = Set<String>()
        func walk(_ item: Any) {
            if let items = item as? [Any] { items.forEach(walk) }
            if let dict = item as? [String:Any] {
                for (field, value) in dict {
                    if ["key","formatString"].contains(field), let key = value as? String {
                        if key.contains("${applicationName}") { found.insert(key) }
                        else if key.range(of: "[가-힣]", options: .regularExpression) != nil {
                            precondition(strings[key] != nil, "Missing App Intent string: \(key)")
                        }
                    }
                    walk(value)
                }
            }
        }
        walk(metadata)
        precondition(found == Set(phrases.keys), "AppShortcut phrase keys do not match metadata")
    }

    @MainActor static func main() throws {
        let lang = CommandLine.arguments[1]
        let (settings, placeholder, element, argument) = samples[lang]!
        let selected = Bundle.main.preferredLocalizations.first
        precondition(selected == lang, "Expected \(lang), got \(selected ?? "nil")")
        if lang == "ko" { try verifyResources() }
        _ = NSApplication.shared
        let menu = TeXwingApplication().makeMenu()
        precondition(menu.items.first?.title == settings)
        precondition(Palette().input.placeholderString == placeholder)
        let window = SettingsWindow(owner: GlobalShortcut(action: {}))
        window.prepareForDisplay()
        window.contentView!.layoutSubtreeIfNeeded()
        precondition(window.title == L10n.text("설정"))
        for label in window.contentView!.subviews.compactMap({ $0 as? NSTextField }) where label.maximumNumberOfLines != 2 {
            precondition(label.frame.width + 1 >= label.intrinsicContentSize.width, "Clipped: \(label.stringValue)")
        }
        precondition(L10n.resultCount(1).contains("1") && L10n.resultCount(12).contains("12"))
        precondition(L10n.format("새 버전 %@ 사용 가능", "1.2.3").contains("1.2.3"))
        let symbols = try table("Symbols", lang)
        let engine = MathEngine()
        MathEngine.shared = engine
        func detail(_ command: String) -> String? { engine.commands.first { $0.name == command }?.detail }
        precondition(detail("\\in") == element && detail("\\Phi") == symbols["phi"])
        precondition(detail("\\Rightarrow") == symbols["Rightarrow"] && detail("\\rightarrow") == symbols["rightarrow"])
        precondition(engine.convert("\\sqrt{}").warning == argument)
        precondition(engine.convert("x \\in A").text == "𝑥 ∈ 𝐴")
        precondition(engine.convert("$f(x)$").text == "𝑓(𝑥)")
        precondition(SpotlightMath.search("\\in").first?.note == element)
        precondition(SpotlightMath.examples().first?.note == L10n.text("예시"))
        precondition(String(localized: LiveTeXwingIntent.title) == L10n.text("TeXwing 수식 미리보기"))
        print("Localization OK [\(lang)] \(settings) · \(placeholder) · \(element) · \(argument)")
    }
}
