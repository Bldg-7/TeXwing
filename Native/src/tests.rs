use super::{Code, Conversion, Diagnostic, Engine, Severity};

fn clean(text: &str) -> Conversion {
    Conversion {
        text: text.to_owned(),
        diagnostics: vec![],
    }
}

#[test]
fn both_alphabets_have_the_same_commands() {
    let a = Engine::new(true).unwrap();
    let b = Engine::new(false).unwrap();
    assert_eq!(a.count(), 899);
    assert!(a
        .dict
        .hints
        .iter()
        .map(|h| &h.name)
        .eq(b.dict.hints.iter().map(|h| &h.name)));
    for (q, italic, roman) in [
        ("f(x) \\in \\mathbb{R}", "𝑓(𝑥) ∈ ℝ", "f(x) ∈ ℝ"),
        ("₩alpha", "𝛼", "α"),
        ("설명 $x_1$ 끝", "설명 𝑥₁ 끝", "설명 x₁ 끝"),
        ("\\sqrt[3]{x}", "∛𝑥", "∛x"),
        ("\\Latex{}", "𝐿ᴬ𝑇ᴇ𝑋", "𝐿ᴬ𝑇ᴇ𝑋"),
    ] {
        assert_eq!(a.convert(q), clean(italic));
        assert_eq!(b.convert(q), clean(roman));
    }
}

#[test]
fn native_dictionary_tables_are_consistent() {
    for (italic, alpha, letter) in [(true, "𝛼", "𝑓"), (false, "α", "f")] {
        let engine = Engine::new(italic).unwrap();
        let d = &engine.dict;
        assert_eq!(d.commands[r"\alpha"], alpha);
        assert_eq!(d.commands[r"\;"], "✐✐");
        assert_eq!(d.letters["f"], letter);
        assert_eq!(d.bb["R"], "ℝ");
        assert_eq!(d.cal["P"], "𝒫");
        assert_eq!(engine.convert(r"\textsc{v}"), clean("ᴠ"));
        let hints = d
            .hints
            .iter()
            .map(|h| h.name.as_str())
            .collect::<std::collections::HashSet<_>>();
        assert_eq!(hints.len(), d.hints.len());
        assert!(d
            .hints
            .iter()
            .any(|h| h.name == r"\alpha" && h.glyph == alpha));
    }
}

#[test]
fn compact_operator_spacing_is_per_conversion() {
    let engine = Engine::new(true).unwrap();
    for (source, spaced, compact) in [
        (r"\lnot(A \lor B)", "¬(𝐴 ∨ 𝐵)", "¬(𝐴∨𝐵)"),
        (r"x \in A", "𝑥 ∈ 𝐴", "𝑥∈𝐴"),
        ("a+b=1", "𝑎 + 𝑏 = 1", "𝑎+𝑏=1"),
        (r"\lnot({A}\lor{B})", "¬(𝐴∨𝐵)", "¬(𝐴∨𝐵)"),
        (r"식 $x=1$ 과 \(a+b\)", "식 𝑥 = 1 과 𝑎 + 𝑏", "식 𝑥=1 과 𝑎+𝑏"),
        (r"결과 \[x=1\] 끝", "결과\n𝑥 = 1\n끝", "결과\n𝑥=1\n끝"),
    ] {
        assert_eq!(engine.convert_with_spacing(source, false), clean(compact));
        assert_eq!(engine.convert_with_spacing(source, true), clean(spaced));
        assert_eq!(engine.convert(source), clean(spaced));
    }
    let roman = Engine::new(false).unwrap();
    for (source, expected) in [
        (r"\lnot(A \lor B)", "¬(A∨B)"),
        (r"a\:+\:b=c\hspace{2}d", "a + b=c  d"),
        (r"\text{a + b} = x", "a + b=x"),
        (r"x=1\newline y=2", "x=1\ny=2"),
    ] {
        assert_eq!(roman.convert_with_spacing(source, false), clean(expected));
    }
    for invalid in [r"\lorB", r"\sqrt{}", r"\mathbb{", r"x\"] {
        let warning = engine.convert(invalid).diagnostics;
        assert!(!warning.is_empty());
        assert_eq!(
            engine.convert_with_spacing(invalid, false).diagnostics,
            warning
        );
    }
}

#[test]
fn invalid_input_has_bounded_work_and_recovery() {
    let engine = Engine::new(true).unwrap();
    assert_eq!(engine.convert(&"x".repeat(8192)).text.chars().count(), 8192);
    assert_eq!(
        engine.convert(&"𝑥".repeat(4097)).diagnostics[0].code,
        Code::TooLong
    );
    assert_eq!(
        engine.convert(&"{".repeat(49)).diagnostics[0].code,
        Code::TooDeep
    );
    assert_eq!(
        engine
            .convert(&format!("{}x{}", "{".repeat(48), "}".repeat(48)))
            .text,
        "𝑥"
    );
    assert_eq!(engine.convert("\\Latex{").text, "𝐿ᴬ𝑇ᴇ𝑋");
    for q in ["\\overset{}{}", "\\stackrel{}{}", "\\underset{}{}"] {
        assert_eq!(engine.convert(q).diagnostics[0].code, Code::EmptyArgument);
    }
    for s in [
        "^".repeat(8192),
        "\\vec".repeat(1900) + "x",
        "\\hat{".repeat(38) + "x" + &"}".repeat(38),
        "\\frac{1}".repeat(500),
        "$".repeat(8191),
        "\\sqrt[".repeat(900),
    ] {
        let result = engine.convert(&s);
        assert!(!result.diagnostics.is_empty(), "{}", &s[..15]);
        assert!(result.text.len() < 1024 * 1024);
        assert_eq!(engine.convert("x^2"), clean("𝑥²"));
    }
}

#[test]
fn malformed_unicode_and_delimiters_do_not_panic() {
    let engine = Engine::new(true).unwrap();
    let tokens = [
        "𝑥", "ᄋ", "나", "＼", "₩", "\\", "\\sqrt", "\\hat", "$", "$$", "\\(", "\\[", "\\]", "\\)",
        "^", "_", "{", "}", "\\matrix", "\\foo", " ", "\\frac", "α", "a", "⁰", "\0", "\u{301}",
    ];
    let mut state = 54321u32;
    for _ in 0..2000 {
        let mut input = String::new();
        for _ in 0..36 {
            state = state.wrapping_mul(1664525).wrapping_add(1013904223);
            input.push_str(tokens[state as usize % tokens.len()]);
        }
        let _ = engine.convert(&input);
    }
}

#[test]
fn fallback_is_lossless_and_local() {
    for italic in [true, false] {
        let engine = Engine::new(italic).unwrap();
        let a = if italic { "𝐴" } else { "A" };
        let b = if italic { "𝐵" } else { "B" };
        for (raw, code) in [
            ("_f", Code::UnsupportedSubscript),
            ("_{dfg}", Code::UnsupportedSubscript),
            ("_{x + f}", Code::UnsupportedSubscript),
            ("_{f−1}", Code::UnsupportedSubscript),
            ("^{n^2}", Code::UnsupportedSuperscript),
            (r"\overrightarrow{AB}", Code::UnsupportedAccent),
            (r"\underset{n\to\infty}{\lim}", Code::UnsupportedAnnotation),
            (r"\binom{n}{k}", Code::Unsupported),
            (r"\underbrace{x+y}_{n}", Code::Unsupported),
            (r"\begin{matrix}a&b\\c&d\end{matrix}", Code::Unsupported),
        ] {
            let source = format!("설명 🙂 $A{raw}+B_x$ 끝");
            for spacing in [true, false] {
                let result = engine.convert_with_spacing(&source, spacing);
                let plus = if spacing { " + " } else { "+" };
                assert_eq!(
                    result.text,
                    format!("설명 🙂 {a}{raw}{plus}{b}ₓ 끝"),
                    "{source}"
                );
                assert_eq!(
                    result.diagnostics,
                    [Diagnostic::new(
                        code,
                        "설명 🙂 $A".encode_utf16().count(),
                        raw.encode_utf16().count()
                    )],
                    "{source}"
                );
                assert_eq!(code.severity(), Severity::Warning);
            }
        }
        for (source, text) in [
            ("A_{x2}", format!("{a}ₓ₂")),
            ("A^{dfg}", format!("{a}ᵈᶠᵍ")),
            (r"\overset{def}{=}", "≝".into()),
            (r"\overset{?}{=}", "≟".into()),
            (r"\text{한글}", "한글".into()),
            (r"\not\in", "∉".into()),
        ] {
            assert_eq!(engine.convert(source), clean(&text), "{source}");
        }
    }
}
#[test]
fn syntax_is_distinct_from_incomplete_input() {
    let e = Engine::new(true).unwrap();
    for (q, code) in [
        ("A_{", Code::UnclosedGroup),
        (r"\al", Code::IncompleteCommand),
        (r"\frac{1}", Code::MissingArgument),
        ("x_", Code::MissingArgument),
        ("$x", Code::UnclosedMath),
    ] {
        let c = e.convert(q);
        assert_eq!(c.diagnostics[0].code, code, "{q}");
        assert_eq!(code.severity(), Severity::Pending);
    }
    for (q, code) in [
        ("A_{}", Code::EmptyArgument),
        ("A}", Code::ExtraBrace),
        (r"A_{\noSuchCommand}", Code::UnknownCommand),
        ("A_^2", Code::Invalid),
        ("x^2^3", Code::Invalid),
        ("x_i^2_j", Code::Invalid),
    ] {
        let c = e.convert(q);
        assert_eq!(c.diagnostics.len(), 1, "{q}");
        assert_eq!(c.diagnostics[0].code, code, "{q}");
        assert_eq!(code.severity(), Severity::Error);
    }
    let c = e.convert(r"💡 $A_f$ 와 \[x_{dfg}\]  $y}$");
    assert_eq!(
        c.diagnostics.iter().map(|d| d.location).collect::<Vec<_>>(),
        [5, 14, 26]
    );
}

#[test]
fn plain_text_and_styled_groups_retain_their_boundaries() {
    let e = Engine::new(true).unwrap();
    assert_eq!(e.convert(r"\text{예시 a + b=c}"), clean("예시 a + b=c"));
    assert_eq!(e.convert("x^2_i"), clean("𝑥²ᵢ"));
    let unsupported = e.convert(r"\mathfrak{a12}+B");
    assert_eq!(unsupported.text, r"\mathfrak{a12} + 𝐵");
    assert_eq!(
        unsupported.diagnostics,
        [Diagnostic::new(
            Code::UnsupportedStyle,
            0,
            r"\mathfrak{a12}".len()
        )]
    );
    let index = e.convert(r"\sqrt[q]{x}");
    assert_eq!(
        index.diagnostics,
        [Diagnostic::new(Code::UnsupportedSuperscript, 6, 1)]
    );
    for arg in [
        "_f",
        "_{n + f}",
        "_{e\u{301}f}",
        "_{f✎✐\u{e002}}",
        r"_{d\alpha}",
        "_{d₩alpha}",
    ] {
        let c = e.convert(&format!("A{arg}+B"));
        assert_eq!(c.text, format!("𝐴{arg} + 𝐵"), "{arg}");
        assert_eq!(c.diagnostics.len(), 1);
    }
}
