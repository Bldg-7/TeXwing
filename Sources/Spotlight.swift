import AppIntents
import AppKit

private struct ClipboardError: LocalizedError {
    var errorDescription: String? { L10n.text("클립보드에 복사할 수 없습니다.") }
}

#if TEST_INTENTS
@MainActor var testClipboard: String?
#endif

@MainActor
func copyToClipboard(_ text: String) throws {
#if TEST_INTENTS
    testClipboard = text
#else
    let clipboard = NSPasteboard.general
    clipboard.clearContents()
    guard clipboard.setString(text, forType: .string) else { throw ClipboardError() }
#endif
}

struct OpenTeXwingIntent: AppIntent {
    static let title: LocalizedStringResource = "TeXwing 수식 창 열기"
    static let description = IntentDescription(
        "실시간 미리보기와 명령어 자동 완성을 사용할 수 있는 수식 창을 엽니다.",
        searchKeywords: ["TeXwing", "LaTeX", "Unicode", "수식"]
    )
    static let supportedModes: IntentModes = .foreground(.immediate)

    @MainActor
    func perform() async throws -> some IntentResult {
        TeXwingBridge.showPanel()
        return .result()
    }
}

struct CopyTeXwingIntent: AppIntent {
    static let title: LocalizedStringResource = "LaTeX를 유니코드로 변환해 복사"
    static let description = IntentDescription(
        "입력한 수식을 TeXwing으로 변환해 일반 텍스트로 복사합니다.",
        searchKeywords: ["TeXwing", "LaTeX", "Unicode", "수식", "복사"]
    )
    static let supportedModes: IntentModes = .background

    @Parameter(title: "LaTeX 수식")
    var expression: String

    static var parameterSummary: some ParameterSummary {
        Summary("TeXwing 수식 \(\.$expression)을 유니코드로 변환해 복사")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let output = TeXwingBridge.convert(expression)
        guard !output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw $expression.needsValueError("변환할 수식을 입력해 주세요.")
        }
        try copyToClipboard(output)
        return .result(value: output)
    }
}

struct TeXwingSymbol: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "수학 기호"
    static let defaultQuery = TeXwingSymbolQuery()
    // Commands, unlike glyphs, distinguish aliases and case (e.g. \Phi and \phi).
    let id: String
    let glyph: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(glyph)  \(id)")
    }
}

struct TeXwingSymbolQuery: EntityStringQuery {
    func suggestedEntities() async throws -> [TeXwingSymbol] {
        try await entities(matching: "")
    }

    func entities(matching string: String) async throws -> [TeXwingSymbol] {
        let prefix = string.trimmingCharacters(in: .whitespacesAndNewlines)
        let query = prefix.isEmpty || prefix.hasPrefix("\\") ? prefix : "\\" + prefix
        let results = await TeXwingBridge.symbols(matching: query)
        return results.map { TeXwingSymbol(id: $0.command, glyph: $0.symbol) }
    }

    func entities(for identifiers: [String]) async throws -> [TeXwingSymbol] {
        // Restore selections in saved shortcuts only when the exact command still exists.
        await MainActor.run {
            identifiers.compactMap { id in
                guard let match = TeXwingBridge.symbols(matching: id).first(where: { $0.command == id }) else {
                    return nil
                }
                return TeXwingSymbol(id: id, glyph: match.symbol)
            }
        }
    }
}

struct FindTeXwingSymbolIntent: AppIntent {
    static let title: LocalizedStringResource = "수학 기호 찾기"
    static let description = IntentDescription(
        "LaTeX 명령어로 기호를 찾아 클립보드에 복사합니다.",
        searchKeywords: ["TeXwing", "LaTeX", "Unicode", "기호", "복사"]
    )
    static let supportedModes: IntentModes = .background

    @Parameter(title: "LaTeX 명령어")
    var symbol: TeXwingSymbol

    static var parameterSummary: some ParameterSummary {
        Summary("TeXwing 수학 기호 \(\.$symbol) 복사")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        try copyToClipboard(symbol.glyph)
        return .result(value: symbol.glyph)
    }
}

struct TeXwingShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LiveTeXwingIntent(),
            phrases: ["\(.applicationName) 수식 미리보기"],
            shortTitle: "수식 미리보기",
            systemImageName: "function"
        )
        AppShortcut(
            intent: OpenTeXwingIntent(),
            phrases: ["\(.applicationName) 수식 창 열기"],
            shortTitle: "수식 창 열기",
            systemImageName: "function"
        )
        AppShortcut(
            intent: CopyTeXwingIntent(),
            phrases: ["\(.applicationName)으로 수식 변환해 복사"],
            shortTitle: "수식 변환해 복사",
            systemImageName: "doc.on.doc"
        )
        AppShortcut(
            intent: FindTeXwingSymbolIntent(),
            phrases: ["\(.applicationName)에서 수학 기호 찾기"],
            shortTitle: "수학 기호 찾기",
            systemImageName: "magnifyingglass"
        )
    }
}
