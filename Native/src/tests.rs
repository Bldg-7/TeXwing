use super::{input, Engine};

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
        assert_eq!(a.convert(q), (italic.into(), ""));
        assert_eq!(b.convert(q), (roman.into(), ""));
    }
}

#[test]
fn invalid_input_has_bounded_work_and_recovery() {
    let engine = Engine::new(true).unwrap();
    assert_eq!(engine.convert(&"x".repeat(8192)).0.chars().count(), 8192);
    assert_eq!(engine.convert(&"𝑥".repeat(4097)).1, input::LONG);
    assert_eq!(engine.convert(&"{".repeat(49)).1, input::DEPTH);
    assert_eq!(
        engine
            .convert(&format!("{}x{}", "{".repeat(48), "}".repeat(48)))
            .0,
        "𝑥"
    );
    assert_eq!(engine.convert("\\Latex{").0, "𝐿ᴬ𝑇ᴇ𝑋");
    for q in ["\\overset{}{}", "\\stackrel{}{}", "\\underset{}{}"] {
        assert_eq!(engine.convert(q), (String::new(), "인수를 입력하세요"));
    }
    for s in [
        "^".repeat(8192),
        "\\vec".repeat(1900) + "x",
        "\\hat{".repeat(38) + "x" + &"}".repeat(38),
        "\\frac{1}".repeat(500),
        "$".repeat(8191),
        "\\sqrt[".repeat(900),
    ] {
        let (value, warning) = engine.convert(&s);
        assert!(!warning.is_empty());
        assert!(value.len() < 1024 * 1024);
        assert_eq!(engine.convert("x^2"), ("𝑥²".into(), ""));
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
