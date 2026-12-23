//! Recursive descent for math groups. Work is bounded independently of input
//! length because repeated accents can expand the output exponentially.
use super::{extras, input, ops, Code, Diagnostic, Dict, Table};
use unicode_normalization::UnicodeNormalization;

// Escape each raw scalar so generated spacing and internal layout symbols do
// not change preserved source. User-supplied escape characters are escaped too.
pub(super) const LITERAL: char = '\u{e002}';
fn literal(chars: &[char]) -> String {
    chars.iter().flat_map(|&c| [LITERAL, c]).collect()
}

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
    pub offsets: Vec<usize>,
    pub i: usize,
    pub groups: usize,
    pub diagnostics: &'a mut Vec<Diagnostic>,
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
    fn report(&mut self, code: Code, start: usize, end: usize) {
        self.diagnostics.push(Diagnostic::new(
            code,
            self.offsets[start],
            self.offsets[end] - self.offsets[start],
        ));
    }
    fn fallback(&mut self, start: usize, code: Code) -> String {
        self.report(code, start, self.i);
        literal(&self.v[start..self.i])
    }
    fn missing(&mut self, start: usize) -> String {
        self.fallback(
            start,
            if self.peek().is_none() {
                Code::MissingArgument
            } else {
                Code::Invalid
            },
        )
    }
    pub fn seq(&mut self, font: Font, depth: usize, group: bool) -> Option<String> {
        let start = self.i;
        let mut out = String::new();
        let mut scripts = (false, false);
        loop {
            if !matches!(font, Font::Text | Font::Style(_, true)) {
                self.skip()
            }
            match self.peek() {
                Some('}') => {
                    self.i += 1;
                    if group {
                        if out.is_empty() {
                            self.report(Code::EmptyArgument, start - 1, self.i);
                        }
                        return Some(out);
                    }
                    self.report(Code::ExtraBrace, self.i - 1, self.i);
                }
                None => {
                    if group {
                        self.report(Code::UnclosedGroup, start - 1, start);
                        return None;
                    }
                    return Some(out);
                }
                ch => {
                    // Both x_i^2 and x^2_i are valid. Repeating a script at
                    // the same level would silently turn x^2^3 into x²³.
                    if matches!(ch, Some('^' | '_')) {
                        let used = if ch == Some('^') {
                            &mut scripts.0
                        } else {
                            &mut scripts.1
                        };
                        if *used {
                            self.report(Code::Invalid, self.i, self.i + 1);
                        }
                        *used = true;
                    } else {
                        scripts = (false, false);
                    }
                    // A free-standing group behaves like mathord. Command
                    // arguments consume their own braces directly in atom().
                    let Some(part) = self.atom(font, depth + 1) else {
                        return if group { None } else { Some(out) };
                    };
                    if ch == Some('{') {
                        out.push('✎');
                    }
                    out += &part;
                    if ch == Some('{') {
                        out.push('✎');
                    }
                }
            }
        }
    }
    fn atom(&mut self, font: Font, depth: usize) -> Option<String> {
        if depth > 128 {
            self.budget = 0;
            return None;
        }
        if !matches!(font, Font::Text | Font::Style(_, true)) {
            self.skip()
        }
        let start = self.i;
        let c = self.peek()?;
        self.i += 1;
        let s = match c {
            '{' => {
                if self.groups >= 48 {
                    self.report(Code::TooDeep, start, self.i);
                    return None;
                }
                self.groups += 1;
                let part = self.seq(font, depth, true);
                self.groups -= 1;
                part?
            }
            '^' | '_' => {
                self.skip();
                match self.peek() {
                    None | Some('}' | '^' | '_') => self.missing(start),
                    _ => {
                        let checkpoint = self.diagnostics.len();
                        let arg = self.atom(font, depth + 1)?;
                        let (table, code) = if c == '^' {
                            (&self.d.sup, Code::UnsupportedSuperscript)
                        } else {
                            (&self.d.sub, Code::UnsupportedSubscript)
                        };
                        if self.diagnostics[checkpoint..]
                            .iter()
                            .any(|d| d.code.severity() != super::Severity::Warning)
                        {
                            // A bad inner command already explains this fallback.
                            literal(&self.v[start..self.i])
                        } else {
                            // One diagnostic for the entire failed script, never one per letter.
                            self.diagnostics.truncate(checkpoint);
                            ops::shift(&arg, table).unwrap_or_else(|| self.fallback(start, code))
                        }
                    }
                }
            }
            _ if input::is_slash(c, self.peek()) => self.command(font, depth)?,
            LITERAL | '✐' | '✎' | '\u{e001}' => literal(&[c]),
            _ => match font {
                Font::Math => {
                    let mut buf = [0; 4];
                    let key: &str = c.encode_utf8(&mut buf);
                    match self.d.letters.get(key) {
                        Some(v) => v.clone(),
                        None => {
                            self.report(Code::UnsupportedCharacter, start, self.i);
                            c.to_string()
                        }
                    }
                }
                Font::Text | Font::Style(_, true)
                    if extras::SPACED.contains(c) || extras::CONDITIONAL.contains(c) =>
                {
                    literal(&[c])
                }
                Font::Style(map, _) => {
                    match extras::ALPHABET.find(c).and_then(|i| map.chars().nth(i)) {
                        Some('�') => self.fallback(start, Code::UnsupportedStyle),
                        Some(mapped) => mapped.to_string(),
                        None => c.to_string(),
                    }
                }
                _ => c.to_string(),
            },
        };
        self.budget = self.budget.saturating_sub(s.len());
        if self.budget == 0 {
            return None;
        }
        Some(s)
    }

    fn styled(&mut self, start: usize, arg: &str, t: &Table) -> String {
        let mut out = String::new();
        for c in arg.chars() {
            let mut buf = [0; 4];
            let raw: &str = c.encode_utf8(&mut buf);
            match t.get(raw) {
                Some(v) if !v.starts_with('\\') => out += v,
                _ => return self.fallback(start, Code::UnsupportedStyle),
            }
        }
        out
    }

    // Unimplemented macros must not recursively rewrite their arguments.
    fn raw_group(&mut self) {
        let start = self.i;
        let close = if self.peek() == Some('[') { ']' } else { '}' };
        let mut depth = 0;
        while let Some(c) = self.peek() {
            self.i += 1;
            if c == '\\' && self.peek().is_some() {
                self.i += 1;
            } else if c == self.v[start] {
                depth += 1;
            } else if c == close {
                depth -= 1;
                if depth == 0 {
                    return;
                }
            }
        }
        self.report(
            if close == ']' {
                Code::UnclosedIndex
            } else {
                Code::UnclosedGroup
            },
            start,
            start + 1,
        );
    }

    fn unsupported(&mut self, start: usize, key: &str) -> String {
        let end = self.i;
        let known = matches!(
            key,
            "\\begin"
                | "\\end"
                | "\\binom"
                | "\\dbinom"
                | "\\tbinom"
                | "\\genfrac"
                | "\\xrightarrow"
                | "\\xleftarrow"
                | "\\underbrace"
                | "\\overbrace"
                | "\\overbracket"
                | "\\underbracket"
                | "\\boxed"
                | "\\fbox"
                | "\\cancel"
                | "\\color"
                | "\\textcolor"
                | "\\colorbox"
                | "\\definecolor"
                | "\\rule"
                | "\\raisebox"
                | "\\resizebox"
                | "\\scalebox"
                | "\\includegraphics"
                | "\\documentclass"
                | "\\usepackage"
                | "\\newcommand"
                | "\\renewcommand"
                | "\\DeclareMathOperator"
                | "\\tikz"
                | "\\tikzpicture"
                | "\\label"
                | "\\ref"
                | "\\tag"
                | "\\section"
                | "\\displaystyle"
                | "\\scriptstyle"
                | "\\limits"
                | "\\nolimits"
                | "\\substack"
                | "\\operatorname"
                | "\\mathop"
                | "\\mathrel"
        );
        if !known && end == self.v.len() && self.d.hints.iter().any(|h| h.name.starts_with(key)) {
            return self.fallback(start, Code::IncompleteCommand);
        }
        self.skip();
        if key == "\\begin" && self.peek() == Some('{') {
            let name = self.i;
            self.raw_group();
            let close: Vec<_> = "\\end"
                .chars()
                .chain(self.v[name..self.i].iter().copied())
                .collect();
            if let Some(n) = self.v[self.i..]
                .windows(close.len())
                .position(|window| window == close)
            {
                self.i += n + close.len();
            } else {
                self.i = self.v.len();
                return self.fallback(start, Code::Invalid);
            }
        } else {
            while matches!(self.peek(), Some('{' | '[')) {
                self.raw_group();
                self.skip();
            }
            if matches!(key, "\\underbrace" | "\\overbrace")
                && matches!(self.peek(), Some('_' | '^'))
            {
                self.i += 1;
                self.skip();
                if self.peek() == Some('{') {
                    self.raw_group();
                } else if self.peek().is_some() {
                    self.i += 1;
                }
            }
            while self.i > end && self.v[self.i - 1].is_whitespace() {
                self.i -= 1;
            }
        }
        if known {
            self.fallback(start, Code::Unsupported)
        } else {
            self.report(Code::UnknownCommand, start, end);
            literal(&self.v[start..self.i])
        }
    }

    fn command(&mut self, font: Font, depth: usize) -> Option<String> {
        let start = self.i - 1;
        while self.peek().is_some_and(|c| c.is_ascii_alphanumeric()) {
            self.i += 1
        }
        if self.i == start + 1 && self.peek().is_some_and(|c| !c.is_whitespace()) {
            self.i += 1
        }
        let mut key = String::from("\\");
        key.extend(&self.v[start + 1..self.i]);
        if key == "\\" {
            if self.peek().is_some_and(char::is_whitespace) {
                self.i += 1;
                return Some("✐".to_owned());
            }
            return Some(self.fallback(start, Code::IncompleteCommand));
        }
        // Keep the dictionary's numeric aliases (\sqrt3, \id1). A digit
        // following an ordinary control word, as in \to0, starts a new atom.
        if !self.d.commands.contains_key(&key) {
            let word = key.trim_end_matches(|c: char| c.is_ascii_digit());
            if word.len() != key.len()
                && !matches!(word, "\\LaTeX" | "\\TeX")
                && self.d.commands.contains_key(word)
            {
                self.i -= key.len() - word.len();
                key.truncate(word.len());
            }
        }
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
        if matches!(key, "\\overbrace" | "\\underbrace") && self.peek() == Some('{') {
            return Some(self.unsupported(start, key));
        }
        if let Some(v) = self.d.commands.get(key) {
            if matches!(key, "\\TeX" | "\\LaTeX") && self.v[self.i..].starts_with(&['{', '}']) {
                self.i += 2;
                return Some(format!("{v}✎"));
            }
            return Some(v.nfc().collect());
        }
        let star = key == "\\frac" && self.peek() == Some('*');
        if star {
            self.i += 1
        }
        let mut radical = String::from("√");
        if key == "\\sqrt" && self.peek() == Some('[') {
            let index_start = self.i + 1;
            if let Some(n) = self.v[index_start..].iter().position(|&c| c == ']') {
                let index: String = self.v[index_start..index_start + n].iter().collect();
                self.i = index_start + n + 1;
                radical = match index.as_str() {
                    "3" => "∛".into(),
                    "4" => "∜".into(),
                    _ => match ops::shift(&index, &self.d.sup) {
                        Some(s) => format!("{s}√"),
                        None => {
                            self.skip();
                            if self.peek() == Some('{') {
                                self.raw_group();
                            }
                            self.report(Code::UnsupportedSuperscript, index_start, index_start + n);
                            return Some(literal(&self.v[start..self.i]));
                        }
                    },
                }
            } else {
                self.i = self.v.len();
                return Some(self.fallback(start, Code::UnclosedIndex));
            }
        }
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
                None => return Some(self.unsupported(start, key)),
            },
        };
        self.skip();
        if self.peek().is_none() || self.peek() == Some('}') {
            let missing = self.missing(start);
            return Some(if key == "\\sqrt" { radical } else { missing });
        }
        let checkpoint = self.diagnostics.len();
        let a = self.atom(f, depth + 1)?;
        if matches!(f, Font::Style(..))
            && self.diagnostics.len() > checkpoint
            && self.diagnostics[checkpoint..]
                .iter()
                .all(|d| d.code == Code::UnsupportedStyle)
        {
            self.diagnostics.truncate(checkpoint);
            return Some(self.fallback(start, Code::UnsupportedStyle));
        }
        if a.is_empty() && (accent.is_some() || matches!(key, "\\mathbb" | "\\mathcal")) {
            return Some(String::new());
        }
        if let Some(mark) = accent {
            if checkpoint != self.diagnostics.len() {
                return Some(literal(&self.v[start..self.i]));
            }
            if a.chars().count() > 1
                && !matches!(key, "\\overline" | "\\underline")
                && !(a.chars().count() == 2
                    && matches!(
                        key,
                        "\\overfrown"
                            | "\\oversmile"
                            | "\\undersmile"
                            | "\\underarrow"
                            | "\\tilde"
                            | "\\widetilde"
                    ))
            {
                return Some(self.fallback(start, Code::UnsupportedAccent));
            }
            return Some(ops::combine(key, &a, mark).nfc().collect());
        }
        Some(match key {
            "\\mathbb" | "\\mathcal" if checkpoint != self.diagnostics.len() => {
                literal(&self.v[start..self.i])
            }
            "\\mathbb" => self.styled(start, &a, &self.d.bb),
            "\\mathcal" => self.styled(start, &a, &self.d.cal),
            "\\frac" => {
                self.skip();
                if matches!(self.peek(), None | Some('}')) {
                    return Some(self.missing(start));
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
                    self.fallback(start, Code::Unsupported)
                }
            }
            "\\phantom" => "✐".repeat(a.chars().count()),
            "\\mathord" => format!("✎{a}✎"),
            "\\matrix" if a.starts_with('[') && a.ends_with(']') => ops::matrix(&a),
            "\\matrix" => self.fallback(start, Code::Unsupported),
            "\\stackrel" | "\\overset" | "\\underset" => {
                self.skip();
                if matches!(self.peek(), None | Some('}')) {
                    return Some(self.missing(start));
                }
                let b = self.atom(font, depth + 1)?;
                if a.is_empty() || b.is_empty() {
                    return Some(String::new());
                }
                if checkpoint != self.diagnostics.len() {
                    return Some(literal(&self.v[start..self.i]));
                }
                if key != "\\underset" && b == "=" {
                    match a.as_str() {
                        "def" | "𝑑𝑒𝑓" => return Some("≝".into()),
                        "?" => return Some("≟".into()),
                        _ => {}
                    }
                }
                let mark = if key == "\\underset" {
                    extras::below(&a)
                } else {
                    extras::above(&a)
                };
                if mark.is_empty() || b.chars().count() != 1 {
                    self.fallback(start, Code::UnsupportedAnnotation)
                } else {
                    format!("{b}{mark}").nfc().collect()
                }
            }
            _ => a,
        })
    }
}
