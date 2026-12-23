import AppIntents
import AppKit
import Foundation

@main struct SpotlightTests {
    @MainActor static func main() async throws {
        MathEngine.shared = MathEngine()
        let query = TeXwingSymbolQuery()
        let suggested = try await query.suggestedEntities()
        let prefix = try await query.entities(matching:"al")
        let explicit = try await query.entities(matching:"\\al")
        let keys = try await query.entities(for:["\\in", "\\forall", "\\exists", "\\mathbb", "\\qxyz"])
        precondition(suggested.first?.id == "\\in")
        precondition(prefix.first?.glyph == "𝛼")
        precondition(prefix.map(\.id) == explicit.map(\.id))
        precondition(keys.map(\.glyph) == ["∈","∀","∃"])
        let square = TeXwingBridge.convert("x^2")
        precondition(square.hasSuffix("²"))
        precondition(TeXwingBridge.convert("A_f") == "𝐴_f")
        for source in ["A_{", "\\madeup", "\\frac{1}", "x}", "$x"] {
            precondition(TeXwingBridge.convert(source).isEmpty && SpotlightMath.exact(source) == nil)
        }
        print("Spotlight query and diagnostic checks passed. No system clipboard access.")
        let live = TeXwingExpressionQuery()
        let examples = try await live.suggestedEntities()
        precondition(examples.first?.result == "𝑓(𝑥)")
        var count = 0
        for (raw, expected) in [
            ("\\LaTeX{}","𝐿ᴬ𝑇ᴇ𝑋"), ("\\Latex{}","𝐿ᴬ𝑇ᴇ𝑋"), ("\\latex","𝐿ᴬ𝑇ᴇ𝑋"),
            ("A_f","𝐴_f"), ("A_{dfg}+B_x","𝐴_{dfg} + 𝐵ₓ"),
            ("f(x)","𝑓(𝑥)"), ("$f$","𝑓"), ("x^2","𝑥²"),
            ("f(x) \\in","𝑓(𝑥) ∈"), ("f(x) \\in \\mathbb{R}","𝑓(𝑥) ∈ ℝ"),
            ("f(x) \\in \\mathb","𝑓(𝑥) ∈ ℝ"), ("x \\subs","𝑥 ⊆"),
            ("\\exi","∃"), ("₩al","𝛼"), ("\\alpha","𝛼"), ("\\Alpha","𝛢"),
            ("\\mathbb{","ℝ"), ("\\mathbb","ℝ"), ("$f(x) \\in$","𝑓(𝑥) ∈"),
            ("\\(",""), ("\\frac{a}{b}","𝑎/𝑏"), ("\\sqrt{x}","√𝑥"),
            ("\\","∈"), ("A_1 \\cup A_2","𝐴₁∪𝐴₂"), ("\\zzqq","")
        ] {
            let hits = try await live.entities(matching:raw)
            let first = hits.first?.result ?? ""
            guard first == expected else {
                print("FAILED search \(raw): expected \(expected), found \(first)")
                exit(1)
            }
            precondition(hits.count <= SpotlightMath.limit)
            precondition(Set(hits.map(\.result)).count == hits.count)
            let restored = try await live.entities(for:hits.map(\.id))
            precondition(restored.map(\.result) == hits.map(\.result))
            count += 1
        }
        let hits = try await live.entities(matching:"f(x) \\in")
        precondition(hits.contains { $0.id == "f(x) \\infty" && $0.result.contains("∞") })
        let invalid = try await live.entities(matching:String(repeating:"x",count:1025))
        precondition(invalid.isEmpty)
        precondition(testClipboard == nil)
        let direct = CopyTeXwingIntent()
        direct.expression = "A_{"
        do {
            _ = try await direct.perform()
            preconditionFailure("An incomplete expression must not overwrite the clipboard")
        } catch {
            precondition(testClipboard == nil)
        }
        direct.expression = "A_{dfg}+B_x"
        _ = try await direct.perform()
        precondition(testClipboard == "𝐴_{dfg} + 𝐵ₓ")
        let chosen = hits.first!
        let intent = LiveTeXwingIntent()
        intent.expression = chosen
        _ = try await intent.perform()
        precondition(testClipboard == "𝑓(𝑥) ∈")
        // Catch a queued window request even if the query ran before launch finished.
        var opens = 0
        TeXwingBridge.installPanelHandler { opens += 1 }
        precondition(opens == 0)
        let app = NSApplication.shared
        let delegate = TeXwingApplication()
        precondition(!delegate.applicationShouldOpenUntitledFile(app))
        precondition(LiveTeXwingIntent.supportedModes == .background)
        for visible in [false, true, false] {
            precondition(!delegate.applicationShouldHandleReopen(app, hasVisibleWindows:visible))
            let rows = try await live.entities(matching:"f(x) \\in")
            precondition(rows.first?.id == chosen.id)
            _ = try await intent.perform()
            precondition(testClipboard == chosen.result)
            precondition(opens == 0 && !app.windows.contains { $0 is PalettePanel })
        }
        _ = try await OpenTeXwingIntent().perform()
        precondition(opens == 1)
        _ = try await intent.perform()
        precondition(opens == 1)
        print("Cold preview, warm preview, reopen with and without windows, and explicit Open passed.")
        print("Live App Intent: \(count) complete/partial inputs, stable IDs, disambiguation and selection -> test clipboard passed.")
        for hit in hits.prefix(3) { print("\(hit.id) -> \(hit.result)") }

    }
}
