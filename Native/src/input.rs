//! Normalize keyboard input, validate braces before recursion and split mixed prose/math.
use super::Engine;
pub const SYNTAX: &str = "변환되지 않은 부분이 있습니다";
pub const DEPTH: &str = "중괄호가 너무 깊게 중첩되어 있습니다";
pub const LONG: &str = "수식을 8,192자 이내로 줄여 주세요";
const LIMIT: usize = 8192;
const LOGOS: [&str; 4] = ["LaTeX", "Latex", "latex", "TeX"];

pub fn normalize(s: &str) -> String {
    let mut chars = s.chars().peekable();
    let mut t = String::with_capacity(s.len());
    while let Some(c) = chars.next() {
        t.push(
            if matches!(c, '₩' | '＼') && chars.peek().map_or(true, |c| c.is_ascii_alphabetic())
            {
                '\\'
            } else {
                c
            },
        );
    }
    t
}

impl Engine {
    pub(super) fn validate(&self, s: &str) -> Result<&'static str, &'static str> {
        if s.encode_utf16().count() > LIMIT {
            return Err(LONG);
        }
        let mut depth = 0;
        let mut invalid = false;
        let mut empty = false;
        let mut command = "";
        let mut trailing = false;
        let mut iter = s.char_indices().peekable();
        while let Some((i, c)) = iter.next() {
            match c {
                '\\' => {
                    while iter.peek().is_some_and(|(_, c)| c.is_ascii_alphanumeric()) {
                        iter.next();
                    }
                    let end = iter.peek().map(|&(j, _)| j).unwrap_or(s.len());
                    command = &s[i + 1..end];
                    if command.is_empty() {
                        iter.next();
                    } else if end == s.len() {
                        trailing = self.dict.functions.contains(&s[i..])
                    }
                    continue;
                }
                '{' => {
                    depth += 1;
                    if depth > 48 {
                        return Err(DEPTH);
                    }
                    if iter.peek().is_some_and(|(_, c)| *c == '}') && !LOGOS.contains(&command) {
                        empty = true;
                    }
                }
                '}' => {
                    depth -= 1;
                    if depth < 0 {
                        invalid = true;
                        depth = 0;
                    }
                }
                _ => {}
            }
            command = "";
        }
        Ok(if invalid || depth != 0 {
            "중괄호를 확인하세요"
        } else if s.ends_with('\\') || trailing {
            "명령어 입력 중"
        } else if empty {
            "인수를 입력하세요"
        } else {
            ""
        })
    }

    pub(super) fn render(&self, s: &str) -> (String, bool) {
        let mut t = s;
        let mut result = String::new();
        let mut mixed = false;
        let mut issue = false;
        let mut budget = 512 * 1024;
        while let Some((start, open, close)) = opening(t) {
            mixed = true;
            let display = open == "\\[" || open == "$$";
            let plain = &t[..start];
            self.plain(
                if display { plain.trim_end() } else { plain },
                &mut result,
                &mut issue,
            );
            if display && !result.is_empty() {
                result.push('\n')
            }
            let body = &t[start + open.len()..];
            let end = closing(body, close);
            let (math, tail) = match end {
                Some(i) => (&body[..i], &body[i + close.len()..]),
                None => {
                    issue = true;
                    (body, "")
                }
            };
            result.push_str(&self.formula(math, &mut issue, &mut budget));
            if budget == 0 {
                return (s.to_owned(), true);
            }
            t = tail;
            if display && !t.is_empty() {
                result.push('\n');
                t = t.trim_start()
            }
        }
        if mixed {
            self.plain(t, &mut result, &mut issue)
        } else {
            result = self.formula(t, &mut issue, &mut budget)
        }
        (result, issue)
    }

    fn plain(&self, s: &str, out: &mut String, issue: &mut bool) {
        let mut iter = s.chars().peekable();
        while let Some(c) = iter.next() {
            if c != '\\' {
                out.push(c);
                continue;
            }
            let mut key = String::new();
            while iter.peek().is_some_and(|c| c.is_ascii_alphanumeric()) {
                key.push(iter.next().unwrap())
            }
            if LOGOS.contains(&key.as_str()) {
                if iter.clone().take(2).eq("{}".chars()) {
                    iter.next();
                    iter.next();
                }
                let name = if key == "TeX" { "\\TeX" } else { "\\LaTeX" };
                if let Some(v) = self.dict.commands.get(name) {
                    out.push_str(v)
                }
            } else if key.is_empty() {
                match iter.next() {
                    Some('\\') => out.push('\n'),
                    Some(ch) => out.push(ch),
                    None => out.push('\\'),
                }
            } else {
                out.push('\\');
                out.push_str(&key);
                *issue = true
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
