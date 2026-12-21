//! Recursive descent for math groups. Work is bounded independently of input
//! length because repeated accents can expand the output exponentially.
use super::{extras, ops, Dict, Table};

#[derive(Clone, Copy, PartialEq)]
pub(super) enum Font {
    Math,
    Roman,
    Text,
    Style(&'static str, bool),
}
pub(super) struct Parser<'a> {
    pub d: &'a Dict,
    pub v: Vec<char>,
    pub i: usize,
    pub issue: bool,
    pub budget: usize,
}

impl Parser<'_> {
    fn peek(&self) -> Option<char> {
        self.v.get(self.i).copied()
    }
    fn skip(&mut self) {
        while self.peek().is_some_and(char::is_whitespace) {
            self.i += 1
        }
    }
    fn fallback(&mut self, text: String) -> String {
        self.issue = true;
        text
    }
    pub fn seq(&mut self, font: Font, depth: usize, group: bool) -> Option<String> {
        let mut out = String::new();
        loop {
            if !matches!(font, Font::Text | Font::Style(_, true)) {
                self.skip()
            }
            match self.peek() {
                Some('{') => {
                    // A free-standing group behaves like mathord. Command
                    // arguments consume their own braces directly in atom().
                    let Some(part) = self.atom(font, depth + 1) else {
                        break;
                    };
                    out.push('✎');
                    out += &part;
                    out.push('✎');
                }
                None => break,
                Some('}') => {
                    self.i += 1;
                    if group {
                        return Some(out);
                    }
                }
                _ => match self.atom(font, depth + 1) {
                    Some(s) => out += &s,
                    None => break,
                },
            }
        }
        if group {
            None
        } else {
            Some(out)
        }
    }
    fn atom(&mut self, font: Font, depth: usize) -> Option<String> {
        if depth > 128 {
            self.issue = true;
            self.budget = 0;
            self.i = self.v.len();
            return None;
        }
        if !matches!(font, Font::Text | Font::Style(_, true)) {
            self.skip()
        }
        let c = self.peek()?;
        self.i += 1;
        let s = match c {
            '{' => self.seq(font, depth, true)?,
            '^' | '_' => {
                self.skip();
                if self.peek().is_none() || self.peek() == Some('}') {
                    self.fallback(c.to_string())
                } else {
                    let arg = self.atom(font, depth + 1)?;
                    let t = if c == '^' { &self.d.sup } else { &self.d.sub };
                    ops::shift(&arg, t).unwrap_or_else(|| self.fallback(format!("{c}{{{arg}}}")))
                }
            }
            '\\' => self.command(font, depth)?,
            _ => match font {
                Font::Math => {
                    let mut buf = [0; 4];
                    let key: &str = c.encode_utf8(&mut buf);
                    match self.d.letters.get(key) {
                        Some(v) => v.clone(),
                        None => self.fallback(c.to_string()),
                    }
                }
                Font::Style(map, _) => extras::ALPHABET
                    .find(c)
                    .and_then(|i| map.chars().nth(i))
                    .filter(|&x| x != '�')
                    .unwrap_or(c)
                    .to_string(),
                _ => c.to_string(),
            },
        };
        self.budget = self.budget.saturating_sub(s.len());
        if self.budget == 0 {
            self.issue = true;
            self.i = self.v.len();
            return None;
        }
        Some(s)
    }
    fn styled(&mut self, key: &str, arg: &str, t: &Table) -> String {
        let mut out = String::new();
        for c in arg.chars() {
            let mut buf = [0; 4];
            let raw: &str = c.encode_utf8(&mut buf);
            match t.get(raw) {
                Some(v) if !v.starts_with('\\') => out += v,
                _ => {
                    let original: String = arg
                        .chars()
                        .map(|c| {
                            self.d
                                .letters
                                .get(&c.to_string())
                                .cloned()
                                .unwrap_or_else(|| c.to_string())
                        })
                        .collect();
                    return self.fallback(format!("{key}{{{original}}}"));
                }
            }
        }
        out
    }
    fn command(&mut self, font: Font, depth: usize) -> Option<String> {
        let start = self.i - 1;
        while self.peek().is_some_and(|c| c.is_ascii_alphanumeric()) {
            self.i += 1
        }
        if self.i == start + 1 && self.peek().is_some_and(|c| !c.is_whitespace()) {
            self.i += 1
        }
        let key: String = self.v[start..self.i].iter().collect();
        let key = match key.as_str() {
            "\\Latex" | "\\latex" => "\\LaTeX",
            other => other,
        };
        if let Font::Style(map, _) = font {
            if Some(map) == extras::font("\\mathbf") {
                if let Some(bold) = extras::bold_greek(key, self.d.italic) {
                    return Some(bold.into());
                }
            }
        }
        if let Some(v) = self.d.commands.get(key) {
            return Some(v.clone());
        }
        if key.len() == 2 && key.as_bytes()[1].is_ascii_alphabetic() {
            return Some(key[1..].to_string());
        }
        let star = key == "\\frac" && self.peek() == Some('*');
        if star {
            self.i += 1
        }
        let mut radical = String::from("√");
        if key == "\\sqrt" && self.peek() == Some('[') {
            let start = self.i + 1;
            if let Some(n) = self.v[start..].iter().position(|&c| c == ']') {
                let index: String = self.v[start..start + n].iter().collect();
                self.i = start + n + 1;
                radical = match index.as_str() {
                    "3" => "∛".into(),
                    "4" => "∜".into(),
                    _ => match ops::shift(&index, &self.d.sup) {
                        Some(s) => format!("{s}√"),
                        None => self.fallback(format!("\\sqrt[{index}]")),
                    },
                }
            } else {
                return Some(self.fallback(key.to_owned()));
            }
        }
        self.skip();
        let accent = ops::mark(key);
        let f = match key {
            "\\mathbb" | "\\mathcal" => Font::Roman,
            "\\text" | "\\mathrm" => Font::Text,
            "\\emph" if self.d.italic => Font::Text,
            "\\emph" => Font::Style(extras::font("\\textit")?, true),
            "\\frac" | "\\sqrt" | "\\pmod" | "\\hspace" | "\\vskip" | "\\phantom" | "\\mathord"
            | "\\overset" | "\\underset" | "\\stackrel" | "\\matrix" => font,
            _ if accent.is_some() => font,
            _ => match extras::font(key) {
                Some(map) => Font::Style(map, key.starts_with("\\text")),
                None => {
                    let mut raw = key.to_owned();
                    while self.peek() == Some('{') {
                        let a = self.atom(font, depth + 1)?;
                        raw.push('{');
                        raw += &a;
                        raw.push('}');
                        self.skip();
                    }
                    return Some(self.fallback(raw));
                }
            },
        };
        if self.peek().is_none() || self.peek() == Some('}') {
            if key == "\\sqrt" {
                return Some(radical);
            }
            return Some(self.fallback(key.to_owned()));
        }
        let a = self.atom(f, depth + 1)?;
        if let Some(mark) = accent {
            return Some(ops::combine(key, &a, mark));
        }
        Some(match key {
            "\\mathbb" => self.styled(key, &a, &self.d.bb),
            "\\mathcal" => self.styled(key, &a, &self.d.cal),
            "\\frac" => {
                if self.peek() != Some('{') {
                    return Some(self.fallback(format!("\\frac{{{a}}}")));
                }
                let b = self.atom(font, depth + 1)?;
                ops::fraction(&a, &b, &self.d.sup, &self.d.sub, star)
            }
            "\\sqrt" => {
                if a.chars().count() > 1 {
                    format!("{radical}({a})")
                } else {
                    format!("{radical}{a}")
                }
            }
            "\\pmod" => format!("✐(mod✐{a})"),
            "\\hspace" | "\\vskip" => {
                if a.is_empty() {
                    String::new()
                } else if let Ok(n) = a.parse::<usize>() {
                    if key == "\\hspace" {
                        "✐".repeat(n.min(128))
                    } else {
                        "\u{e001}".repeat(n.min(128))
                    }
                } else {
                    self.fallback(format!("{key}{{{a}}}"))
                }
            }
            "\\phantom" => "✐".repeat(a.chars().count()),
            "\\mathord" => format!("✎{a}✎"),
            "\\matrix" => {
                self.issue |= self.d.italic || !a.starts_with('[') || !a.ends_with(']');
                ops::matrix(&a)
            }
            "\\stackrel" | "\\overset" | "\\underset" => {
                self.skip();
                if self.peek().is_none() || self.peek() == Some('}') {
                    return Some(self.fallback(format!("{key}{{{a}}}")));
                }
                let b = self.atom(font, depth + 1)?;
                let mark = if key == "\\underset" {
                    extras::below(&a)
                } else {
                    extras::above(&a)
                };
                self.issue |= mark.is_empty() || b.is_empty();
                let mid = b.chars().count() / 2;
                let mut out = String::new();
                for (i, c) in b.chars().enumerate() {
                    out.push(c);
                    if i == mid {
                        out += mark
                    }
                }
                out
            }
            "\\text" if !a.is_ascii() => self.fallback(format!("{key}{{{a}}}")),
            _ => a,
        })
    }
}
