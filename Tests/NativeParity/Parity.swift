import Foundation

private struct Fixtures: Decodable {
    struct Formula: Decodable {
        let input: String
        let math: String
        let roman: String?
        let status: String?

        func difference(_ result: Conversion, italic: Bool) -> String? {
            let expected = italic ? math : (roman ?? math)
            let actual = result.diagnostics.first?.code ?? (result.isComplete ? nil : "pending")
            guard expected.utf8.elementsEqual(result.text.utf8), status == actual,
                  status != "empty_argument" || !result.canCommit else {
                return "\(String(reflecting: input.prefix(100))) expected \(String(reflecting: expected)) [\(status ?? "-")] got \(String(reflecting: result.text.prefix(100))) [\(actual ?? "-")]"
            }
            return nil
        }
    }

    struct Hint: Decodable {
        let name: String
        let insert: String
        let glyph: String
        let roman: String?
        let detail: String
        let rank: Int
    }

    var conversions: [String: [Formula]]
    let hints: [Hint]
    var search: [String: [String]]
}

@main struct Parity {
    @MainActor static func main() throws {
        let file = URL(fileURLWithPath: CommandLine.arguments[1])
        let verbose = CommandLine.arguments.contains("--verbose")
        var fixtures = try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: file))
        // Generate oversized inputs here and reuse the expected hint order for full-list searches.
        for input in [String(repeating: "x", count: 8193), String(repeating: "𝑥", count: 4097)] {
            fixtures.conversions["warnings and bounds"]?.append(
                .init(input: input, math: "", roman: nil, status: "too_long"))
        }
        let names = fixtures.hints.map(\.name)
        fixtures.search[""] = names
        fixtures.search["\\"] = names
        let previews = fixtures.conversions["typing", default: []].filter {
            [#"f(x) \in \mathbb{R}"#, "₩alpha", #"\frac{a}{b}"#].contains($0.input)
        }
        guard previews.count == 3, names.count == 899, Set(names).count == names.count,
              fixtures.search.count == 924, Set(names).isSubset(of: fixtures.search.keys),
              fixtures.conversions.values.reduce(0, { $0 + $1.count }) == 1655 else {
            print("Incomplete regression fixtures")
            exit(1)
        }

        var failures = 0
        for italic in [true, false] {
            let mode = italic ? "math" : "roman"
            let engine = MathEngine(italic: italic)
            guard engine.engineIssue == nil, engine.commands.count == names.count else {
                print("Initialization failed", engine.engineIssue ?? "", engine.commands.count)
                exit(1)
            }

            func report(_ group: String, _ count: Int, _ differences: [String]) {
                print("\(mode) \(group) \(count - differences.count)/\(count)")
                for row in differences.prefix(verbose ? differences.count : 5) { print("  \(row)") }
                failures += differences.count
            }

            // Previewing the opposite style must leave the engine's default unchanged.
            var styleErrors = [String]()
            for sample in previews {
                let preview = engine.convert(sample.input, italic: !italic)
                let normal = engine.convert(sample.input)
                if let error = sample.difference(preview, italic: !italic) ?? sample.difference(normal, italic: italic) {
                    styleErrors.append(error)
                }
            }
            report("style override + default", previews.count, styleErrors)

            let hintErrors = zip(fixtures.hints, engine.commands).compactMap { expected, actual -> String? in
                let glyph = italic ? expected.glyph : (expected.roman ?? expected.glyph)
                guard expected.name == actual.name, expected.insert == actual.insert,
                      glyph.utf8.elementsEqual(actual.glyph.utf8),
                      expected.rank == actual.rank, expected.detail == actual.detail else {
                    return "expected \(expected) got \(actual)"
                }
                return nil
            }
            report("hint fields and rank", names.count, hintErrors)

            var searchErrors = [String]()
            for (query, expected) in fixtures.search.sorted(by: { $0.key < $1.key }) {
                let actual = engine.matching(query).map(\.name)
                if expected != actual {
                    let i = zip(expected, actual).prefix(while: { $0 == $1 }).count
                    searchErrors.append("\(String(reflecting: query)) rank \(i) expected \(expected.dropFirst(i).first ?? "-") got \(actual.dropFirst(i).first ?? "-")")
                }
            }
            report("search order", fixtures.search.count, searchErrors)

            for (group, samples) in fixtures.conversions.sorted(by: { $0.key < $1.key }) {
                let errors = samples.compactMap { sample in
                    sample.difference(engine.convert(sample.input, italic: italic), italic: italic)
                }
                report(group, samples.count, errors)
            }
        }
        if failures > 0 { print("Regression failures \(failures)"); exit(1) }
        print("All native regression checks passed")
    }
}
