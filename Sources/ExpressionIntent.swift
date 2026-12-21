import AppIntents
import Foundation

/// A selected row represents one complete expression. Spotlight owns the
/// parameter editor and its menu; there is no panel or event tap on this path.
struct TeXwingExpression: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "LaTeX 수식"
    static let defaultQuery = TeXwingExpressionQuery()
    let id: String
    let result: String
    let note: String

    var displayRepresentation: DisplayRepresentation {
        if note.isEmpty {
            return DisplayRepresentation(title: "\(result)", subtitle: "\(id)")
        }
        return DisplayRepresentation(title: "\(result)", subtitle: "\(id)  ·  \(note)")
    }
}

struct TeXwingExpressionQuery: EntityStringQuery {
    func suggestedEntities() async throws -> [TeXwingExpression] {
        // Do not retain the user's previous expressions, including search prefixes.
        await MainActor.run { SpotlightMath.examples() }
    }

    func entities(matching string: String) async throws -> [TeXwingExpression] {
        try Task.checkCancellation()
        let found = await MainActor.run { SpotlightMath.search(string) }
        try Task.checkCancellation()
        return found
    }

    func entities(for identifiers: [String]) async throws -> [TeXwingExpression] {
        // Never rerun completion when resolving a saved entity. Its ID is the
        // completed expression, not the partial text originally typed.
        await MainActor.run { identifiers.compactMap { SpotlightMath.exact($0) } }
    }
}

@MainActor enum SpotlightMath {
    static let maxUnits = 1024
    static let limit = 8
    static let templates = [
        "mathbb":["R","N","Z","Q","C"], "mathcal":["P","F"], "mathscr":["L"],
        "mathbf":["v"], "mathrm":["A"], "mathfrak":["g"], "sqrt":["x"],
        "frac":["1}{2"], "vec":["v"], "bar":["x"], "hat":["x"], "overline":["AB"]
    ]
    static func examples() -> [TeXwingExpression] {
        ["f(x)", "x \\in A", "\\exists x \\in A", "\\alpha", "\\mathbb{R}", "A_1 \\cup A_2"]
            .compactMap { exact($0,note:L10n.text("예시")) }
    }
    static func exact(_ source: String, note: String = "") -> TeXwingExpression? {
        guard !source.isEmpty, source.utf16.count <= maxUnits,
              !source.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else { return nil }
        let conversion = MathEngine.shared.convert(source, italic:MathEngine.usesMathLetters)
        guard conversion.warning == nil, !conversion.text.isEmpty else { return nil }
        return TeXwingExpression(id:source,result:conversion.text,note:note)
    }

    static func search(_ input:String) -> [TeXwingExpression] {
        guard input.utf16.count <= maxUnits else { return [] }
        let raw = input.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !raw.isEmpty else { return examples() }
        var rows: [TeXwingExpression] = []
        var seen = Set<String>()
        func append(_ source: String, _ note: String = "") {
            guard rows.count < limit, let row = exact(source,note:note),
                  seen.insert(row.result).inserted else { return }
            rows.append(row)
        }
        let source = raw.replacingOccurrences(of:"[₩＼](?=[A-Za-z]|$)",with:"\\\\",options:.regularExpression)
        // Allow completion before a final $ or a final \) as well as plain math.
        var body = source, closer = ""
        for (start,end) in [("$$","$$"),("$","$"),("\\(","\\)"),("\\[","\\]")] {
            if body.hasPrefix(start) && body.hasSuffix(end) && body.count >= start.count + end.count {
                body.removeLast(end.count)
                closer = end
                break
            }
        }
        // A closing delimiter is optional while the expression is being typed.
        if closer.isEmpty {
            if body.hasPrefix("$") && body.filter({ $0 == "$" }).count == 1 { closer = "$" }
            else if body.hasPrefix("\\(") && !body.contains("\\)") { closer = "\\)" }
            else if body.hasPrefix("\\[") && !body.contains("\\]") { closer = "\\]" }
        }
        let text = body as NSString
        let span = CommandSpan.find(in:body,selection:NSRange(location:text.length,length:0))
        let engine = MathEngine.shared
        guard let span else {
            append(body+closer)
            // When the user has started typing \mathbb{, give explicit examples.
            if body.hasSuffix("{") {
                let stem = String(body.dropLast())
                if let word = CommandSpan.find(in:stem, selection:NSRange(location:stem.utf16.count,length:0)),
                   let args = templates[String(word.prefix.dropFirst())] {
                    for arg in args { append(body + arg + "}" + closer, L10n.text("인수 예시")) }
                }
            }
            return rows
        }
        let options = engine.matching(span.prefix).filter { $0.name.lowercased().hasPrefix(span.prefix.lowercased()) }
        let before = text.substring(to:span.range.location)
        if let first = options.first, first.accepts(span.prefix) && !first.needsArgument {
            append(body+closer, first.detail)
        } else if options.isEmpty {
            append(body+closer)
        }
        for c in options.prefix(48) {
            if rows.count == limit { break }
            if c.needsArgument {
                guard let samples = templates[String(c.name.dropFirst())] else { continue }
                for sample in samples.prefix(c.name == span.prefix ? 5 : 1) {
                    append(before + c.name + "{" + sample + "}" + closer,L10n.text("인수 예시"))
                }
            } else if c.glyph != "⋯" {
                append(before + c.name + closer, c.detail)
            }
        }
        return rows
    }
}

struct LiveTeXwingIntent: AppIntent {
    static let title: LocalizedStringResource = "TeXwing 수식 미리보기"
    static let description = IntentDescription(
        "LaTeX 수식을 입력하고 유니코드 결과를 선택해 복사합니다. 명령어 일부를 입력하면 완성된 수식을 제안합니다.",
        searchKeywords: ["TeXwing","LaTeX","TeX","수식","미리보기","변환","기호","유니코드"]
    )
    static let supportedModes: IntentModes = .background
    static let isDiscoverable = true

    @Parameter(title: "LaTeX 수식")
    var expression: TeXwingExpression

    static var parameterSummary: some ParameterSummary {
        Summary("TeXwing 수식 미리보기 \(\.$expression) 복사")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let value = expression.result
        guard !value.isEmpty else {
            throw $expression.needsValueError("목록에서 수식을 선택해 주세요.")
        }
        try copyToClipboard(value)
        return .result(value:value)
    }
}
