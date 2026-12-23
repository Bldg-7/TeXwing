import Foundation

@main struct Tests {
    @MainActor static func main() {
        let e = MathEngine()
        var failed = 0, cases = 0
        func expect(_ ok: Bool, _ what: String) {
            cases += 1
            if !ok { print("FAIL " + what); failed += 1 }
        }
        print("Loaded \(e.commands.count) commands. \(e.engineIssue ?? "")")
        expect(e.commands.count > 800, "dictionary")
        for (source, value) in [
            ("f(x)", "𝑓(𝑥)"), ("$f$", "𝑓"), ("$f(x)$", "𝑓(𝑥)"),
            ("다음 $f(x)$", "다음 𝑓(𝑥)"), ("\\alpha","𝛼"), ("\\in","∈"), ("\\infty","∞"),
            ("x^2", "𝑥²"), ("A_1 \\cup A_2","𝐴₁∪𝐴₂"),
            ("\\forall x \\in A","∀𝑥∈𝐴"), ("\\mathbb{R}", "ℝ"),
            ("\\mathcal{P}(A)", "𝒫(𝐴)"), ("\\exists x \\in A","∃𝑥∈𝐴"),
            ("\\sqrt{x}", "√𝑥"), ("\\frac{a}{b}", "𝑎/𝑏"),
            ("\\neg\\exists y (y \\in X)", "¬∃𝑦(𝑦∈𝑋)"), ("\\land","∧"),
            ("\\notin","∉"), ("\\leq","≤"),("f: A \\to B","𝑓∶𝐴→𝐵"),
            ("\\(f(x)\\)","𝑓(𝑥)"), ("\\subseteq", "⊆"), ("\\iff","⟺")
        ] {
            let r = e.convert(source)
            expect(r.text.filter{!$0.isWhitespace} == value.filter{!$0.isWhitespace} && r.diagnostics.isEmpty && r.isComplete, "\(source) got \(r)")
        }
        expect(e.convert("f(x)", italic: false).text == "f(x)", "plain")
        expect(e.convert("₩alpha").text == "𝛼", "Korean keyboard")
        expect(e.convert("f(x) \\in \\mathbb{R}").text == "𝑓(𝑥) ∈ ℝ", "real function")
        for (command, symbol) in [("\\le", "≤"), ("\\ge", "≥"), ("\\ne", "≠")] {
            let result = e.convert(command)
            expect(result.text == symbol && result.diagnostics.isEmpty && result.isComplete, "built-in shorthand \(command)")
        }
        for (source, value, code) in [
            ("A_f","𝐴_f","unsupported_subscript"),
            ("A_{dfg}+B_x","𝐴_{dfg} + 𝐵ₓ","unsupported_subscript"),
            ("A_{i + f}","𝐴_{i + f}","unsupported_subscript"),
            ("x^{n^2}","𝑥^{n^2}","unsupported_superscript"),
            (#"\overrightarrow{AB}"#,#"\overrightarrow{AB}"#,"unsupported_accent"),
            (#"\binom{n}{k}"#,#"\binom{n}{k}"#,"unsupported"),
            (#"\underset{n\to\infty}{\lim}"#,#"\underset{n\to\infty}{\lim}"#,"unsupported_annotation")
        ] {
            let result = e.convert(source)
            expect(result.canCommit && result.text == value && result.diagnostics.count == 1
                   && result.diagnostics.first?.code == code && result.diagnostics.first?.severity == .warning,
                   "\(source) fallback \(result)")
        }
        let mixed = e.convert("🌱 $A_{dfg}$ 와 $x}$")
        expect(!mixed.canCommit && mixed.diagnostics.map(\.code) == ["extra_brace","unsupported_subscript"]
               && mixed.diagnostics.last?.range == NSRange(location: 5, length: 6), "UTF-16 and severity order \(mixed)")
        for source in ["A_{", "x_", "\\subse", "\\frac{1}", "$x"] {
            let result = e.convert(source)
            expect(!result.canCommit && !result.isComplete && result.diagnostics.isEmpty, "pending \(source)")
        }
        for source in ["A}", "A_{}", "A_{\\unknown}"] {
            let result = e.convert(source)
            expect(!result.canCommit && result.diagnostics.first?.severity == .error, "syntax \(source)")
        }
        let standard = MathEngine(italic: false)
        expect(standard.matching("\\alpha").first?.glyph == "α", "roman Greek")
        expect(standard.convert("\\alpha + f(x)").text == "α + f(x)", "roman defaults")
        expect(e.convert("\\alpha + f(x)").text == "𝛼 + 𝑓(𝑥)", "math defaults")
        for source in ["\\overset{}{}", "\\underset{}{}", "\\stackrel{}{}"] {
            let result = e.convert(source)
            expect(result.text.isEmpty && result.diagnostics.first?.code == "empty_argument", "empty stack \(source)")
        }
        let logo = "𝐿ᴬ𝑇ᴇ𝑋"
        for name in ["\\LaTeX", "\\Latex", "\\latex"] {
            let hint = e.matching(name).first
            expect(hint?.name == "\\LaTeX" && hint?.glyph == logo && hint?.insert == "\\LaTeX", "canonical hint for \(name)")
            for source in [name, name + "{}"] {
                for italic in [true, false] {
                    let result = e.convert(source, italic: italic)
                    expect(result.text == logo && result.diagnostics.isEmpty && result.isComplete, "\(source), italic \(italic) got \(result)")
                }
            }
        }
        for (source, value) in [
            ("\\Latex{}word $x$ and $\\LaTeX{}$", logo + "word 𝑥 and " + logo),
            ("\\Latex{}x", logo + "𝑥"), ("\\Latex{a}", logo + "𝑎"),
            ("\\Latex{}\\mathrm{f}", logo + "f"), ("\\TeX{}", "𝑇ᴇ𝑋")
        ] {
            let result = e.convert(source)
            expect(result.text == value && result.diagnostics.isEmpty && result.isComplete, "\(source) got \(result)")
        }
        expect(e.convert("\\\\Latex{}", italic: false).text == "Latex", "escaped logo")
        expect(e.convert("\\LatexExtra").text == "\\LatexExtra", "longer command")
        expect(e.convert("\\Latex2").text == "\\Latex2", "digit in command")
        expect(e.convert("\\Latex{} + \\sqrt{}").diagnostics.first?.code == "empty_argument", "other empty argument")
        expect(e.convert("\\unknown").diagnostics.first?.code == "unknown_command", "unknown command")
        expect(!e.convert("\\mathbb{").isComplete, "unclosed")
        expect(e.convert(String(repeating: "x", count: 8193)).text == "", "oversized input")
        expect(e.matching("\\in").first?.glyph == "∈", "exact ranking")
        expect(e.matching("al").first?.name == "\\alpha", "prefix")
        expect(e.matching("\\").count > 800, "empty prefix")
        let input = "𝑥 \\subse + 1"
        if let span = CommandSpan.find(in: input, selection:NSRange(location:7,length:0)) {
            expect(span.prefix == "\\sub" && span.range == NSRange(location:3, length:6), "UTF16")
        } else { expect(false,"cursor") }
        expect(CommandSpan.find(in: "\\\\x", selection: NSRange(location:3,length:0)) == nil, "escaped backslash")
        if let frac = e.matching("\\frac").first {
            let r = CommandSpan.replacement(frac, in:"\\fr",range:NSRange(location:0,length:3))
            expect(r.string == "\\frac{}{}" && r.cursor == 6,"template")
            let other = CommandSpan.replacement(frac, in:"\\fr{x}{y}",range:NSRange(location:0,length:3))
            expect(other.string == "\\frac", "existing argument")
        }
        for hint in e.commands { _ = e.convert(hint.insert) }
        print("\(cases) tests, \(failed) failed. Exercised \(e.commands.count) command templates.")
        if failed > 0 { exit(1) }
    }
}
