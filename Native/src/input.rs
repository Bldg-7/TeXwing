//! Split mixed prose/math while retaining absolute UTF-16 source locations.
use super::{Code, Conversion, Diagnostic, Engine};
const LOGOS: [&str; 4] = ["LaTeX", "Latex", "latex", "TeX"];

pub fn is_slash(c: char, next: Option<char>) -> bool {
    c == '\\' || (matches!(c, '₩' | '＼') && next.map_or(true, |c| c.is_ascii_alphabetic()))
}

impl Engine {
    pub(super) fn render(&self, s: &str, auto_spacing: bool) -> Conversion {
        let mut t = s;
        let mut result = Conversion::default();
        let mut base = 0;
        let mut budget = 512 * 1024;
        while let Some((start, open, close)) = opening(t) {
            let display = open == "\\[" || open == "$$";
            let plain = &t[..start];
            self.plain(
                if display { plain.trim_end() } else { plain },
                base,
                &mut result,
            );
            base += plain.encode_utf16().count();
            if display && !result.text.is_empty() {
                result.text.push('\n')
            }
            let body = &t[start + open.len()..];
            let (math, tail) = match closing(body, close) {
                Some(i) => (&body[..i], &body[i + close.len()..]),
                None => {
                    result
                        .diagnostics
                        .push(Diagnostic::new(Code::UnclosedMath, base, open.len()));
                    (body, "")
                }
            };
            base += open.len();
            result.text.push_str(&self.formula(
                math,
                base,
                auto_spacing,
                &mut result.diagnostics,
                &mut budget,
            ));
            if budget == 0 {
                return Conversion::failure(Code::TooComplex);
            }
            t = tail;
            base += math.encode_utf16().count() + close.len();
            if display && !t.is_empty() {
                result.text.push('\n');
                t = t.trim_start();
                base += tail[..tail.len() - t.len()].encode_utf16().count();
            }
        }
        if base == 0 {
            result.text = self.formula(t, 0, auto_spacing, &mut result.diagnostics, &mut budget);
            if budget == 0 {
                return Conversion::failure(Code::TooComplex);
            }
        } else {
            self.plain(t, base, &mut result);
            result.text = result.text.trim().to_owned();
        }
        if result.diagnostics.iter().any(|d| d.code == Code::TooDeep) {
            result.text = s.to_owned();
        }
        result
    }

    fn plain(&self, s: &str, mut base: usize, result: &mut Conversion) {
        let out = &mut result.text;
        let mut iter = s.chars().peekable();
        while let Some(c) = iter.next() {
            let start = base;
            base += c.len_utf16();
            if !is_slash(c, iter.peek().copied()) {
                out.push(c);
                continue;
            }
            let mut key = String::new();
            while iter.peek().is_some_and(|c| c.is_ascii_alphanumeric()) {
                key.push(iter.next().unwrap())
            }
            base += key.len();
            if LOGOS.contains(&key.as_str()) {
                if iter.clone().take(2).eq("{}".chars()) {
                    iter.next();
                    iter.next();
                    base += 2;
                }
                let name = if key == "TeX" { "\\TeX" } else { "\\LaTeX" };
                if let Some(v) = self.dict.commands.get(name) {
                    out.push_str(v)
                }
            } else if key.is_empty() {
                if let Some(ch) = iter.next() {
                    base += ch.len_utf16();
                    out.push(if ch == '\\' { '\n' } else { ch });
                } else {
                    out.push(c);
                }
            } else {
                out.push(c);
                out.push_str(&key);
                result
                    .diagnostics
                    .push(Diagnostic::new(Code::Unsupported, start, base - start));
            }
        }
    }
}
fn opening(s: &str) -> Option<(usize, &'static str, &'static str)> {
    let mut it = s.char_indices();
    while let Some((i, c)) = it.next() {
        match c {
            '$' => {
                return if s[i..].starts_with("$$") {
                    Some((i, "$$", "$$"))
                } else {
                    Some((i, "$", "$"))
                }
            }
            '\\' => match it.next() {
                Some((_, '(')) => return Some((i, "\\(", "\\)")),
                Some((_, '[')) => return Some((i, "\\[", "\\]")),
                _ => {}
            },
            _ => {}
        }
    }
    None
}
fn closing(s: &str, close: &str) -> Option<usize> {
    let mut it = s.char_indices();
    while let Some((i, c)) = it.next() {
        if s[i..].starts_with(close) {
            return Some(i);
        }
        if c == '\\' {
            it.next();
        }
    }
    None
}
