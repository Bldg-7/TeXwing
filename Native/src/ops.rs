use super::{extras, Table};
pub fn mark(k: &str) -> Option<char> {
    Some(match k {
        "\\overline" => '\u{305}',
        "\\underline" => '\u{332}',
        "\\vec" | "\\overrightarrow" => '\u{20d7}',
        "\\hvec" => '\u{20d1}',
        "\\overfrown" => '\u{361}',
        "\\oversmile" => '\u{35d}',
        "\\undersmile" => '\u{35c}',
        "\\hat" | "\\widehat" => '\u{302}',
        "\\not" => '\u{338}',
        "\\tilde" | "\\widetilde" => '\u{303}',
        "\\dot" => '\u{307}',
        "\\ddot" => '\u{308}',
        "\\dddot" => '\u{20db}',
        "\\ddddot" => '\u{20dc}',
        "\\overleftarrow" => '\u{20d6}',
        "\\underarrow" => '\u{362}',
        "\\underharpoon" => '\u{20ec}',
        "\\acute" => '\u{301}',
        "\\grave" => '\u{300}',
        "\\bar" => '\u{304}',
        "\\breve" => '\u{306}',
        "\\check" => '\u{30c}',
        "\\mathring" => '\u{30a}',
        _ => return None,
    })
}
pub fn combine(key: &str, a: &str, mark: char) -> String {
    match (key, a) {
        ("\\dot", "=") => return "≐".into(),
        ("\\dot", "≡") => return "⩧".into(),
        ("\\tilde" | "\\widetilde", "⟶" | "→") => return "⥲".into(),
        _ => {}
    }
    if a.chars().count() == 2
        && matches!(
            key,
            "\\overfrown"
                | "\\oversmile"
                | "\\undersmile"
                | "\\underarrow"
                | "\\tilde"
                | "\\widetilde"
        )
    {
        let mut cs = a.chars();
        let m = if mark == '\u{303}' { '\u{360}' } else { mark };
        return format!("{}{m}{}", cs.next().unwrap(), cs.next().unwrap());
    }
    a.chars().flat_map(|c| [c, mark]).collect()
}
pub fn shift(s: &str, t: &Table) -> Option<String> {
    let mut result = String::new();
    for c in s.chars() {
        let mut buf = [0; 4];
        let part: &str = c.encode_utf8(&mut buf);
        result += t.get(part)?;
    }
    Some(result)
}
// A complete radical, even with a parenthesized argument, binds as one
// denominator. An adjoining factor or sum still needs outer parentheses.
fn single_radical(s: &str) -> bool {
    let Some(t) = s.strip_prefix(['√', '∛', '∜']) else {
        return false;
    };
    if t.chars().count() == 1 {
        return true;
    }
    let Some(inner) = t.strip_prefix('(').and_then(|s| s.strip_suffix(')')) else {
        return false;
    };
    let mut depth = 0;
    for c in inner.chars() {
        match c {
            '(' => depth += 1,
            ')' => depth -= 1,
            _ => {}
        }
        if depth < 0 {
            return false;
        }
    }
    depth == 0
}
pub fn fraction(a: &str, b: &str, sup: &Table, sub: &Table, star: bool) -> String {
    if star {
        let special = match (a, b) {
            ("1", "2") => "½",
            ("1", "3") => "⅓",
            ("2", "3") => "⅔",
            ("1", "4") => "¼",
            ("3", "4") => "¾",
            ("1", "5") => "⅕",
            ("2", "5") => "⅖",
            ("3", "5") => "⅗",
            ("4", "5") => "⅘",
            ("1", "6") => "⅙",
            ("5", "6") => "⅚",
            ("1", "7") => "⅐",
            ("1", "8") => "⅛",
            ("3", "8") => "⅜",
            ("5", "8") => "⅝",
            ("7", "8") => "⅞",
            ("1", "9") => "⅑",
            ("1", "10") => "⅒",
            _ => "",
        };
        if !special.is_empty() {
            return special.into();
        }
    }
    // Function names such as sin are one token, not three independent exponent letters.
    let has_word = |s: &str| {
        [
            "sin", "cos", "tan", "log", "lim", "exp", "min", "max", "ln", "det", "arg", "sec",
            "cot", "csc", "mod", "inf", "sup",
        ]
        .iter()
        .any(|name| s.contains(name))
    };
    if !has_word(a) && !has_word(b) {
        if let (Some(num), Some(den)) = (shift(a, sup), shift(b, sub)) {
            return format!("{num}∕{den}");
        }
    }
    let above = has_word(a)
        || a.chars()
            .any(|c| extras::LOOSE.contains(c) || matches!(c, '✐' | '✎' | '√' | '∛' | '∜'));
    let below = b
        .chars()
        .filter(|&c| !extras::ATTACHED.contains(c) && !matches!(c, '✐' | '✎'))
        .take(2)
        .count()
        > 1
        && !single_radical(b);
    let flank = |s: &str, paren| {
        if paren {
            format!("({s})")
        } else {
            s.to_owned()
        }
    };
    format!("{}/{}", flank(a, above), flank(b, below))
}
pub fn matrix(s: &str) -> String {
    if !(s.starts_with('[') && s.ends_with(']')) {
        return format!("\\matrix{{{s}}}");
    }
    let rows = s[1..s.len() - 1].split("][").collect::<Vec<_>>();
    rows.iter()
        .enumerate()
        .map(|(i, row)| {
            let (left, right) = if rows.len() == 1 {
                ('[', ']')
            } else if i == 0 {
                ('⎡', '⎤')
            } else if i + 1 == rows.len() {
                ('⎣', '⎦')
            } else {
                ('⎢', '⎥')
            };
            format!("{left}✐{}✐{right}", row.replace(',', "✐"))
        })
        .collect::<Vec<_>>()
        .join("\u{e001}")
}
