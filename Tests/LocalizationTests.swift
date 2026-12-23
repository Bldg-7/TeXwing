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

    @MainActor final class TestSources: InputSourceSettings {
        var status: InputSourceStatus = .notAdded
        var requests = 0
        var failure: InputSourceError?
        func add() async throws {
            requests += 1
            await Task.yield()
            if let failure { throw failure }
            status = .added
        }
    }

    @MainActor static func verifyInputMethod(owner: GlobalShortcut) async -> SettingsWindow {
        let sources = TestSources()
        var destinations = [InputSettingsDestination]()
        var alerts = [String]()
        var canOpen = true
        let window = SettingsWindow(owner:owner, inputSources:sources, openInputSettings: {
            destinations.append($0)
            return canOpen
        }, showInputAlert: { alert in
            alerts.append(alert.messageText)
            return .alertFirstButtonReturn
        })
        window.prepareForDisplay()
        let view = window.contentView!
        let switches = view.subviews.compactMap { $0 as? NSSwitch }
        precondition(switches.count == 3)
        let labels = view.subviews.compactMap { $0 as? NSTextField }
        let title = labels.first { $0.stringValue == L10n.text("TeXwing IME (실험 기능)") }!
        precondition(title.stringValue.contains("TeXwing IME"))
        let status = labels.first { $0.stringValue == L10n.text("입력 소스에 추가 안 됨") }!
        let button = view.subviews.compactMap { $0 as? NSButton }.first { $0.title == L10n.text("입력기 설정") }!
        func check(_ text: String, pending: Bool = false) {
            view.layoutSubtreeIfNeeded()
            precondition(!button.isHidden && button.isEnabled == !pending && button.action != nil)
            precondition(!status.isHidden && status.stringValue == L10n.text(text))
            for label in [title, status] {
                precondition(label.frame.width + 1 >= label.intrinsicContentSize.width, label.stringValue)
                precondition(label.frame.maxX < button.frame.minX)
            }
            precondition(button.frame.width + 1 >= button.intrinsicContentSize.width)
            precondition(button.frame.maxX <= view.bounds.maxX)
        }
        func click() {
            precondition(button.sendAction(button.action, to:button.target))
        }
        func add() async {
            click()
            check("입력 소스에 추가 중…", pending:true)
            window.prepareForDisplay()
            check("입력 소스에 추가 중…", pending:true)
            click() // Even a direct action sent while disabled must be ignored.
            for _ in 0..<200 where !button.isEnabled { await Task.yield() }
            precondition(button.isEnabled)
        }
        check("입력 소스에 추가 안 됨")
        precondition(button.toolTip?.contains("TeXwing IME") == true)
        precondition(sources.requests == 0 && destinations.isEmpty)
        await add()
        check("입력 소스에 추가됨")
        precondition(sources.requests == 1 && destinations.isEmpty && alerts.isEmpty)
        click()
        check("입력 소스에 추가됨")
        precondition(destinations == [.keyboard] && sources.requests == 1)
        sources.status = .unknown
        window.prepareForDisplay()
        check("입력 소스 상태 확인 불가")
        click()
        precondition(destinations == [.keyboard, .keyboard] && sources.requests == 1 && alerts.isEmpty)
        sources.status = .notAdded
        sources.failure = .change
        window.prepareForDisplay()
        await add()
        check("입력 소스에 추가 안 됨")
        precondition(sources.requests == 2 && destinations.count == 2 && alerts.isEmpty)
        sources.status = .added
        window.prepareForDisplay()
        check("입력 소스에 추가됨")
        sources.status = .notAdded
        window.prepareForDisplay()
        for error in [InputSourceError.folderAccess, .registration, .installation] {
            sources.failure = error
            await add()
            precondition(alerts.last == error.localizedDescription)
            precondition(destinations.last == (error == .folderAccess ? .folder : .keyboard))
            check("입력 소스에 추가 안 됨")
        }
        sources.failure = nil
        sources.status = .added
        window.prepareForDisplay()
        canOpen = false
        click()
        precondition(alerts.last == L10n.text("시스템 설정 → 키보드 → 텍스트 입력 → 편집"))
        check("입력 소스에 추가됨")
        return window
    }

    // The test bundle has a unique identifier, isolated from the user's settings.
    @MainActor static func verifyOperatorSpacing(in window: SettingsWindow) async throws {
        let title = L10n.text("연산자 자동 띄어쓰기")
        let toggle = window.contentView!.subviews.compactMap { $0 as? NSSwitch }
            .first { $0.accessibilityLabel() == title }!
        precondition(toggle.state == .on && MathEngine.usesOperatorSpacing)
        let engine = MathEngine.shared
        let source = "\\lnot(A \\lor B)"
        let palette = Palette()
        let glass = palette.panel.contentView!.subviews.compactMap { $0 as? NSGlassEffectView }.first!
        let preview = glass.contentView!.subviews.compactMap { $0 as? PaletteContent }.first!
        let output = preview.subviews.compactMap { $0 as? NSTextField }.first!
        palette.input.stringValue = source
        for enabled in [true, false, true] {
            if enabled != MathEngine.usesOperatorSpacing {
                toggle.state = enabled ? .on : .off
                precondition(toggle.sendAction(toggle.action, to: toggle.target))
                toggle.state = enabled ? .off : .on
                window.prepareForDisplay()
                precondition(toggle.state == (enabled ? .on : .off))
            }
            precondition(MathEngine.usesOperatorSpacing == enabled && MathEngine.shared === engine)
            let expected = enabled ? "¬(𝐴 ∨ 𝐵)" : "¬(𝐴∨𝐵)"
            palette.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: palette.input))
            precondition(output.stringValue == expected && output.toolTip == expected)
            precondition(engine.convert(source, italic: false).text == (enabled ? "¬(A ∨ B)" : "¬(A∨B)"))
            let row = SpotlightMath.search(source).first!
            precondition(row.id == source && row.result == expected)
            let intent = LiveTeXwingIntent()
            intent.expression = row
            _ = try await intent.perform()
            precondition(testClipboard == expected)
            precondition(TeXwingBridge.convert("x \\in A") == (enabled ? "𝑥 ∈ 𝐴" : "𝑥∈𝐴"))
        }
    }

    @MainActor static func verifyDiagnostics(_ engine: MathEngine, lang: String, argument: String) throws {
        let strings = try table("Localizable", lang)
        let error = engine.convert("\\sqrt{}")
        precondition(!error.canCommit && error.diagnostics.first?.severity == .error)
        precondition(error.diagnosticSummary == argument)
        let pending = engine.convert("A_{")
        precondition(!pending.isComplete && !pending.canCommit && pending.diagnosticSummary == nil)
        precondition(pending.incompleteMessage == strings["닫는 중괄호가 필요합니다"])

        let index = engine.convert("\\sqrt[3")
        precondition(!index.canCommit && index.incompleteMessage == strings["닫는 대괄호가 필요합니다"])

        let warning = engine.convert("A_{dfg}")
        let message = strings["‘%@’에 해당하는 유니코드 아래첨자가 없어 원문을 유지했습니다"]!
            .replacingOccurrences(of: "%@", with: "dfg")
        precondition(warning.canCommit && warning.diagnostics.first?.severity == .warning)
        precondition(warning.diagnosticSummary == message, lang)
        precondition(engine.convert("A_{%s}").diagnosticSummary?.contains("%s") == true)

        let pair = engine.convert("A_{dfg}+B_f")
        let more = strings["외 %ld건"]!.replacingOccurrences(of: "%ld", with: "1")
        precondition(pair.diagnosticSummary == "\(message) \(more)", lang)
    }

    @MainActor static func main() async throws {
        let lang = CommandLine.arguments[1]
        let (settings, placeholder, element, argument) = samples[lang]!
        let selected = Bundle.main.preferredLocalizations.first
        precondition(selected == lang, "Expected \(lang), got \(selected ?? "nil")")
        if lang == "ko" { try verifyResources() }
        _ = NSApplication.shared
        let application = TeXwingApplication()
        let shortcut = GlobalShortcut(action:{})
        defer { withExtendedLifetime((application, shortcut)) {} }
        let menu = application.makeMenu()
        precondition(menu.items.first?.title == settings)
        precondition(Palette().input.placeholderString == placeholder)
        let window = await verifyInputMethod(owner:shortcut)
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
        try verifyDiagnostics(engine, lang: lang, argument: argument)
        precondition(engine.convert("x \\in A").text == "𝑥 ∈ 𝐴")
        precondition(engine.convert("$f(x)$").text == "𝑓(𝑥)")
        precondition(SpotlightMath.search("\\in").first?.note == element)
        precondition(SpotlightMath.examples().first?.note == L10n.text("예시"))
        precondition(String(localized: LiveTeXwingIntent.title) == L10n.text("TeXwing 수식 미리보기"))
        try await verifyOperatorSpacing(in: window)
        print("Localization OK [\(lang)] \(settings) · \(placeholder) · \(element) · \(argument)")
    }
}
