import Foundation

private let typing = [
    #"f(x) \in \mathbb{R}"#, #"A_1 \cup A_2"#, #"\alpha"#, "₩alpha", "x^2",
    "$f$", #"\frac{a}{b}"#, #"\sqrt{x}"#, #"\mathcal{P}(A)"#, #"\Latex{}"#
]
private let formulas = [
    "f(x)", #"x \in A"#, #"\forall x \in A"#, #"\exists y \in B"#,
    #"\neg\exists y (y \in X)"#, #"A_1 \cap A_2"#, "x^{12}+y_{23}", "x^2+y^2=z^2",
    "f^{-1}(B_1)", #"x \notin \emptyset"#, #"A \subseteq B"#, #"\mathbb{N} \subseteq \mathbb{R}"#,
    #"\frac{1}{2}"#, #"\frac{x^2}{y_1}"#, #"\sqrt{\frac{1}{2}}"#, #"\frac{1}{\sqrt{x}}"#,
    #"\sqrt{x^2+y^2}"#, #"\frac{\alpha}{\beta}"#, #"\sum_{i=1}^{n}i"#, #"\int_0^1 x^2 dx"#,
    #"\hat{x}+\bar{y}"#, #"\mathbf{v}"#, #"\mathcal{P}(A_1 \cup A_2)"#, #"\alpha \to \beta"#,
    "₩forall x ₩in A", "＼alpha", "다음 $f(x)$", #"조건 $x \in A$ 성립"#,
    #"함수 \(f(x)\)"#, #"범위 \[x \in \mathbb{R}\]"#, #"\Latex{}word $x$ and $\LaTeX{}$"#,
    #"\LaTeX{}x"#, #"\TeX{}"#, #"\text{확률} = p"#, #"f: A \to B"#, #"\(f(x) \in \mathbb{R}\)"#,
    #"\forall y(\exists x(f(x) \in B_1 \land f(x) = y) \implies y \in B_1)"#,
    #"\exists x \in A_1 \cup A_2"#, #"\neg\exists y\,(y \in X)"#, #"y \in f(A_1 \cup A_2)"#,
    #"A \cap (B \cup C) = (A \cap B) \cup (A \cap C)"#, #"\forall x \in \mathbb{R}, x^2 \geq 0"#,
    #"\langle u,v\rangle=\|u\|\|v\|\cos\theta"#, #"\frac{\partial L}{\partial w_{11}}"#,
    #"\int_a^b f(x)dx"#, #"\sum_{i=1}^n i=\frac{n(n+1)}{2}"#, #"\sqrt{\frac{a+b}{c+d}}"#,
    #"\frac{1}{1+\frac{1}{x}}"#, #"\lim_{x \to 0}\frac{\sin x}{x}=1"#, #"\mathbb{R}^{m \times n}"#,
    #"\nabla f(P) \cdot d"#, #"\frac{-b \pm \sqrt{b^2-4ac}}{2a}"#, #"\left(\frac{a}{b}\right)"#,
    #"\LaTeX2"#, "식 $x^2$ 와 $y_1$ 비교", #"$\alpha$와 $\beta$"#
]
private let edges = [
    "", "\\", #"\fr"#, #"f(x) \in \mathb"#, #"\mathbb{"#, #"\frac{a}"#, #"\unknown"#,
    #"\\Latex"#, "x_", #"\LaTeXExtra"#, #"\sqrt{}"#, "x}", "p^", #"\mathbb R"#,
    #"\Latex{} + \sqrt{}"#, #"\LaTeX{}"#, #"\latex{}"#, #"\Latex{a}"#, #"\Latex{}\mathrm{f}"#,
    String(repeating: "{", count: 49) + "x" + String(repeating: "}", count: 49),
    String(repeating: "x", count: 8193), String(repeating: "𝑥", count: 4097)
]
private let grid: [String] = {
    let atoms = ["a", "b", "1", "2", "x^2", "x_1", "a+b", #"\alpha"#,
                 #"\sqrt{z}"#, #"\sin x"#, #"\frac{1}{2}"#, #"\mathbb{R}"#]
    var result = [String]()
    for a in atoms {
        for b in atoms {
            result += [#"\frac{\#(a)}{\#(b)}"#, #"\sqrt{\#(a)+\#(b)}"#, #"\#(a) \leq \#(b)"#]
        }
    }
    return result
}()
private let extended = [
    #"\sqrt[3]{xy}"#, #"\sqrt[n]{x}"#, #"\vec{AB}"#, #"\frac{ab}{cd}"#, #"\frac{1}{x^2+y^2}"#,
    #"\frac{a+b}{a-b}"#, #"\sqrt{\frac{1+x}{2}}"#, #"\sum_{k=0}^{\infty} x^k"#,
    #"\mathfrak{Abc}"#, #"\mathbb{ABC123}"#, #"\mathbf{\alpha}"#, #"\mathcal{123}"#,
    #"\text{hello world}"#, #"\mathrm{d}x"#, #"\sqrt[4]{\frac{a}{b}}"#, #"\textbf{A test}"#,
    #"\sin^2 x + \cos^2 x = 1"#, #"\matrix{[1,2][3,4]}"#, #"\overset{.}{x}"#,
    #"\overline{a+b}"#, #"\binom{n}{k}"#, #"\{x \mid x > 1\}"#, #"\infty + \infty"#,
    "₩1000", "₩", "₩alpha", "𝑥 + 𝑦", "면적 $A=πr^2$", "한글 문장", "  $x$  ",
    #"가격 \$5, 식 $f(x)$"#, #"문장 \(f(x)\) 다음 $y$"#, #"$$x + y$$"#, #"\[x \in A\]"#,
    "a+b-c", "3/2", "1.25", "x!=y", "P(A|B)", "f: A → B", "x_1^2 + x_2^2",
    #"\frac 1 2"#, #"\foo{x}"#, #"\sqrt{x"#, #"x^{"#, #"a\"#, #"\\x"#, #"\LaTeX2a"#,
    #"\alpha_1 \cdot \beta_2"#, #"\phi(x) = \int_{-\infty}^x f(t)\,dt"#
]

private let realistic = [
    #"f^{-1}(B_1) = \{x \in A \mid f(x) \in B_1\}"#,
    #"f(A_1 \cup A_2) = f(A_1) \cup f(A_2)"#,
    #"f^{-1}(B_1 \cap B_2) = f^{-1}(B_1) \cap f^{-1}(B_2)"#,
    #"\forall x \in \mathbb{R},\quad x^2 \geq 0"#,
    #"\mathbb{N}\subseteq\mathbb{Z}\subseteq\mathbb{Q}\subseteq\mathbb{R}"#,
    #"\int_a^b f'(x)\,dx=f(b)-f(a)"#,
    #"f(x_k)-f(x_{k-1})\approx f'(x_{k-1})\Delta x"#,
    #"\langle u,v \rangle = u^T G v"#,
    #"\sqrt{\langle u,u\rangle}"#,
    #"\sqrt{1-x^2}"#,
    #"\theta_G=\cos^{-1}\left(\frac{\langle u,v\rangle_G}{\|u\|_G\|v\|_G}\right)"#,
    #"\nabla f(P) \cdot d = \lim_{h\to0}\frac{f(P+hd)-f(P)}{h}"#,
    #"\frac{\partial^2 L}{\partial w_{11}\partial w_{12}}"#,
    #"\sum_{i=1}^n \frac{1}{i^2} = \frac{\pi^2}{6}"#,
    #"W_0 + \Delta W"#,
    #"A \in \mathbb{R}^{r \times k}, B \in \mathbb{R}^{d \times r}, r \ll \min(d,k)"#,
    #"q(x_t\mid x_{t-1})=\mathcal{N}(\sqrt{1-\beta_t}x_{t-1},\beta_t I)"#,
    #"f(x)=x^2+2x+1"#,
    #"\lim_{x\rightarrow\infty}\frac{1}{x}=0"#,
    #"3 \times 10^{-8}"#,
    #"x = \frac{-b\pm\sqrt{b^2-4ac}}{2a}"#,
    #"\frac{a+b}{c+d}"#,
    #"\frac{\sqrt{x^2+y^2}}{\sqrt{a^2+b^2}}"#,
    #"\frac{\sqrt{2}}{2}"#,
    #"\sqrt[3]{x^3+y^3}"#,
    #"\sqrt{\frac{1}{2}}"#,
    #"\sqrt{x_1^2}"#,
    #"\frac{\alpha+\beta}{\gamma}"#,
    #"|\mathcal{P}(A)|=2^n"#,
    #"\forall x\left(P(x)\Rightarrow Q(x)\right)"#,
    #"\neg\exists y(y\in X)"#,
    #"A \setminus B"#,
    #"\forall x\in A,\ \exists y\in B:f(x)=y"#,
    #"\alpha_1+\alpha_2"#,
    #"\sin^2 x+\cos^2 x=1"#,
    #"x_n \xrightarrow{n \to \infty} x"#,
    #"\vec{v} \cdot \vec{w}"#,
    #"\sum_{k=0}^{n}\binom{n}{k}=2^n"#,
    #"함수 $f(x)=x^2$의 미분은 $f'(x)=2x$이다."#,
    #"집합 $A_1 \cup A_2$와 $B_1 \cap B_2$"#,
    #"\LaTeX{} 수식 $f(x)$"#,
    #"x \in \mathbb R"#,
    #"\mathcal P(A)"#,
    #"x_{i+1}"#,
    #"(a+b)^2=a^2+2ab+b^2"#,
    #"\sum_{i=1}^{n} i^2 = \frac{n(n+1)(2n+1)}{6}"#,
    #"\prod_{i=1}^n i=n!"#,
    #"a \equiv b \pmod{n}"#,
    #"e^{i\pi}+1=0"#,
    #"\mathbb{R} \to \mathbb{R}"#,
    #"\log_2 3"#,
    #"\alpha \neq \beta"#,
    #"\ell_2"#,
    #"\begin{matrix}a&b\\c&d\end{matrix}"#,
    #"x = y \Longleftrightarrow f(x)=f(y)"#,
    #"\mathcal{L}(x,\lambda) = f(x) + \lambda g(x)"#
]

private func filled(_ hint: OracleHint) -> String {
    let special = [
        #"\hspace"#: "2", #"\vskip"#: "2", #"\matrix"#: "[a,b][c,d]", #"\not"#: "=",
        #"\overset"#: "+", #"\underset"#: "+", #"\stackrel"#: "+", #"\pmod"#: "5",
        #"\mathbb"#: "R", #"\mathcal"#: "P"
    ]
    var s = hint.insert
    let first = s.range(of: "{}")!
    s.replaceSubrange(first, with: "{" + (special[hint.name] ?? "x") + "}")
    return s.replacingOccurrences(of: "{}", with: "{y}")
}

private func describe(_ s: String) -> String {
    if s.count > 120 { return String(reflecting: s.prefix(100)) + "… (\(s.utf16.count) UTF-16 units)" }
    return String(reflecting: s)
}

// Cases that intentionally differ from MatTalX have an explicit output and
// diagnostic expectation. Everything else stays on the legacy byte comparison.
private func revised(_ input: String, italic: Bool) -> (text: String, code: String?)? {
    switch input {
    case "₩", "₩al", "₩alp", "₩alph", #"\frac{a}"#: return (input, "pending")
    case #"\text{확률} = p"#: return (italic ? "확률 = 𝑝" : "확률 = p", nil)
    case #"\vec{AB}"#: return (input, "unsupported_accent")
    case #"\matrix{[1,2][3,4]}"#: return ("⎡ 1 2 ⎤\n⎣ 3 4 ⎦", nil)
    case #"\matrix{[a,b][c,d]}"#: return (italic ? "⎡ 𝑎 𝑏 ⎤\n⎣ 𝑐 𝑑 ⎦" : "⎡ a b ⎤\n⎣ c d ⎦", nil)
    case #"\binom{n}{k}"#, #"\begin{matrix}a&b\\c&d\end{matrix}"#: return (input, "unsupported")
    case #"\frac 1 2"#: return ("¹∕₂", nil)
    case #"\foo{x}"#: return (input, "unknown_command")
    case #"\nabla f(P) \cdot d = \lim_{h\to0}\frac{f(P+hd)-f(P)}{h}"#:
        return ((italic ? "∇𝑓(𝑃)·𝑑" : "∇f(P)·d") + " = limₕ  \u{362}  ₀ᶠ⁽ᴾ⁺ʰᵈ⁾⁻ᶠ⁽ᴾ⁾∕ₕ", nil)
    case #"\forall x\in A,\ \exists y\in B:f(x)=y"#: return (italic ? "∀𝑥 ∈ 𝐴, ∃𝑦 ∈ 𝐵∶𝑓(𝑥) = 𝑦" : "∀x ∈ A, ∃y ∈ B:f(x) = y", nil)
    case #"x_n \xrightarrow{n \to \infty} x"#: return (italic ? #"𝑥ₙ\xrightarrow{n \to \infty}𝑥"# : #"xₙ\xrightarrow{n \to \infty}x"#, "unsupported")
    case #"\sum_{k=0}^{n}\binom{n}{k}=2^n"#: return (#"∑ₖ₌₀ⁿ\binom{n}{k} = 2ⁿ"#, "unsupported")
    case #"e^{i\pi}+1=0"#: return (italic ? #"𝑒^{i\pi} + 1 = 0"# : #"e^{i\pi} + 1 = 0"#, "unsupported_superscript")
    case #"\\"#: return ("", nil)
    case #"\not{=}"#: return ("≠", nil)
    case #"\overset{+}{y}"#, #"\underset{+}{y}"#, #"\stackrel{+}{y}"#: return (input, "unsupported_annotation")
    default: return nil
    }
}

private extension Conversion {
    var status: String? { diagnostics.first?.code ?? (isComplete ? nil : "pending") }
}

@MainActor @main struct Parity {
    static func main() {
        let args = CommandLine.arguments
        let url = URL(fileURLWithPath: args[1])
        let probe = args.contains("--probe"), verbose = args.contains("--verbose")
        var failures = 0
        let prefixes = typing.flatMap { s in (1...s.count).map { String(s.prefix($0)) } }
        for italic in [true, false] {
            let mode = italic ? "math" : "roman"
            let reference = Oracle(url: url, italic: italic)
            let engine = MathEngine(italic: italic)
            guard reference.engineIssue == nil, engine.engineIssue == nil,
                  reference.commands.count == 899, engine.commands.count == 899 else {
                print("Initialization failed", reference.engineIssue ?? "", engine.engineIssue ?? "",
                      reference.commands.count, engine.commands.count)
                exit(1)
            }

            func report(_ group: String, _ count: Int, _ differences: [String], required: Bool = true) {
                print("\(mode) \(required ? "core" : "probe") \(group) \(count - differences.count)/\(count)")
                for row in differences.prefix(verbose ? differences.count : 5) { print("  \(row)") }
                if required { failures += differences.count }
            }

            @MainActor func compare(_ group: String, _ inputs: [String], required: Bool = true) {
                var bad = [String]()
                for query in inputs {
                    let a = reference.convert(query, italic: italic)
                    let b = engine.convert(query, italic: italic)
                    if let expected = revised(query, italic: italic) {
                        if !expected.text.utf8.elementsEqual(b.text.utf8) || expected.code != b.status {
                            bad.append("\(describe(query)) expected \(describe(expected.text)) [\(expected.code ?? "-")] got \(describe(b.text)) [\(b.status ?? "-")]")
                        }
                    } else if !a.text.utf8.elementsEqual(b.text.utf8) || (a.warning != nil) != (b.status != nil) {
                        bad.append("\(describe(query)) JS=\(describe(a.text)) [\(a.warning ?? "-")] Rust=\(describe(b.text)) [\(b.status ?? "-")]")
                    }
                }
                report(group, inputs.count, bad, required: required)
            }

            let samples = [#"f(x) \in \mathbb{R}"#, "₩alpha", #"\frac{a}{b}"#]
            var modeErrors = [String]()
            for q in samples {
                // An explicit preview in the other style must not change the instance default.
                let override = engine.convert(q, italic: !italic)
                let normal = engine.convert(q)
                let expectedOverride = reference.convert(q, italic: !italic)
                let expectedNormal = reference.convert(q, italic: italic)
                if !override.text.utf8.elementsEqual(expectedOverride.text.utf8)
                    || !normal.text.utf8.elementsEqual(expectedNormal.text.utf8)
                    || (normal.status != nil) != (expectedNormal.warning != nil) || (override.status != nil) != (expectedOverride.warning != nil) {
                    modeErrors.append("\(describe(q)) preview \(describe(override.text)) default \(describe(normal.text))")
                }
            }
            report("style override + default", samples.count, modeErrors)

            let entries = reference.commands
            let mismatches = zip(entries, engine.commands).compactMap { a, b -> String? in
                guard a.name == b.name, a.insert == b.insert, a.glyph.utf8.elementsEqual(b.glyph.utf8),
                      a.rank == b.rank, a.detail == b.detail else {
                    return "JS=\(a) Rust=\(b)"
                }
                return nil
            }
            report("hint fields and rank", entries.count, mismatches)
            var queries = Set(entries.map(\.name))
            queries.formUnion(["", "al", "\\", #"\Latex"#, #"\latex"#, #"\SUB"#, #"\sub"#, #"\math"#, #"\lef"#])
            for q in prefixes {
                if let i = q.lastIndex(where: { "\\₩＼".contains($0) }) {
                    let suffix = q[q.index(after: i)...]
                    if suffix.allSatisfy({ $0.isLetter || $0.isNumber }) { queries.insert("\\" + suffix) }
                }
            }
            var bad = [String]()
            for q in queries.sorted() {
                let a = reference.matching(q).map(\.name)
                let b = engine.matching(q).map(\.name)
                if a != b {
                    let i = zip(a, b).prefix(while: { $0 == $1 }).count
                    bad.append("\(describe(q)) rank \(i) JS=\(a.dropFirst(i).first ?? "-") Rust=\(b.dropFirst(i).first ?? "-")")
                }
            }
            report("search order", queries.count, bad)
            let functions = entries.filter { $0.insert.contains("{}") }
            guard functions.count == 50 else { print("Changed template inventory"); exit(1) }
            let emptyStacks = Set([#"\stackrel"#, #"\overset"#, #"\underset"#])
            compare("typing", prefixes)
            compare("formulas", formulas)
            compare("extended syntax", extended)
            compare("realistic formulas", realistic)
            compare("warnings and bounds", edges)
            compare("simple commands", entries.filter { !$0.insert.contains("{}") }.map(\.insert))
            compare("filled templates", functions.map(filled))
            compare("empty templates", functions.filter { !emptyStacks.contains($0.name) }.map(\.insert))
            compare("combinations", grid)
            // The old converter literally emits "undefined" for these invalid expressions.
            // Require an argument warning without making that string a product requirement.
            let stackInputs = functions.filter { emptyStacks.contains($0.name) }.map(\.insert)
            var warnings = [String]()
            for query in stackInputs {
                let a = reference.convert(query, italic: italic), b = engine.convert(query, italic: italic)
                if a.warning != "인수를 입력하세요" || b.diagnostics.first?.code != "empty_argument" || b.canCommit { warnings.append(query) }
            }
            report("empty stack warnings", stackInputs.count, warnings)
            if probe {
                compare("legacy undefined text", stackInputs, required: false)
            }
        }
        if failures > 0 { print("Core parity failures \(failures)"); exit(1) }
        print("All core parity checks passed")
    }
}
