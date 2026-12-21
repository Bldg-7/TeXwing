mod data;
mod input;
#[rustfmt::skip]
#[path = "../data/extras.rs"]
mod extras;
mod ops;
use extras::{CONDITIONAL, SPACED};
use serde::Deserialize;
use std::collections::{HashMap, HashSet};
use unicode_normalization::UnicodeNormalization;
type Table = HashMap<String, String>;
#[derive(Deserialize)]
struct Hint {
    name: String,
    insert: String,
    glyph: String,
    detail: String,
    #[serde(skip)]
    rank: usize,
    #[serde(skip)]
    folded: String,
}
#[derive(Deserialize)]
struct Dict {
    hints: Vec<Hint>,
    #[serde(skip)]
    functions: HashSet<String>,
    #[serde(skip)]
    italic: bool,
    commands: Table,
    letters: Table,
    sub: Table,
    sup: Table,
    bb: Table,
    cal: Table,
}
pub struct Engine {
    dict: Dict,
    ids: Vec<u32>,
}
impl Engine {
    pub fn new(italic: bool) -> Result<Self, serde_json::Error> {
        let bytes: &[u8] = if italic {
            include_bytes!("../data/italic.json")
        } else {
            include_bytes!("../data/roman.json")
        };
        let mut d: Dict = serde_json::from_slice(bytes)?;
        d.italic = italic;
        d.commands
            .insert("\\longrightsquiglearrow".to_owned(), "⟿".to_owned());
        for h in &mut d.hints {
            if h.insert.contains("{}") {
                d.functions.insert(h.name.clone());
            }
            let key = h.name.trim_start_matches('\\');
            h.rank = data::PREFERRED
                .iter()
                .position(|&k| k == key)
                .unwrap_or(1000);
            h.folded = h.name.to_lowercase();
            if let Some(s) = data::detail(key).or_else(|| data::detail(&key.to_lowercase())) {
                h.detail = s.into()
            }
        }
        d.hints
            .sort_unstable_by(|a, b| a.rank.cmp(&b.rank).then_with(|| a.name.cmp(&b.name)));
        Ok(Self {
            dict: d,
            ids: Vec::new(),
        })
    }
    pub fn count(&self) -> usize {
        self.dict.hints.len()
    }
    pub fn matching(&self, prefix: &str) -> Vec<u32> {
        if prefix == "\\" {
            return (0..self.count() as u32).collect();
        }
        let lower = prefix.to_lowercase();
        let mut classes: [Vec<u32>; 4] = Default::default();
        for (i, h) in self.dict.hints.iter().enumerate() {
            let kind = if h.name == prefix
                || (h.name == "\\LaTeX" && matches!(prefix, "\\Latex" | "\\latex"))
            {
                0
            } else if h.name.starts_with(prefix) {
                1
            } else if h.folded.starts_with(&lower) {
                2
            } else if lower.len() >= 3 && h.folded.contains(lower.trim_start_matches('\\')) {
                3
            } else {
                continue;
            };
            classes[kind].push(i as u32);
        }
        classes.into_iter().flatten().collect()
    }
    fn formula(&self, s: &str, issue: &mut bool, budget: &mut usize) -> String {
        let mut p = Parser {
            d: &self.dict,
            v: s.chars().collect(),
            i: 0,
            issue: false,
            budget: *budget,
        };
        let raw = p.seq(Font::Math, 0, false).unwrap_or_default();
        *issue |= p.issue;
        *budget = p.budget;
        if p.budget == 0 {
            return s.to_owned();
        }
        let mut out = String::with_capacity(raw.len());
        let mut defer_space = false;
        let mut suppress = false;
        let mut input = raw.chars().peekable();
        while let Some(ch) = input.next() {
            if ch == '✎' {
                if out.ends_with(' ') {
                    out.pop();
                }
                suppress = true;
                continue;
            }
            let next_mark = input.peek().is_some_and(|&c| extras::NO_SPACE.contains(c));
            let spaced = SPACED.contains(ch);
            let binary = CONDITIONAL.contains(ch)
                && out
                    .chars()
                    .next_back()
                    .is_some_and(|c| extras::OPERANDS.contains(c));
            if (spaced || binary) && !suppress && !out.is_empty() && !out.ends_with([' ', '\n']) {
                out.push(' ')
            }
            suppress = false;
            out.push(match ch {
                '✐' => ' ',
                '\u{e001}' => '\n',
                _ => ch,
            });
            if next_mark {
                defer_space |= spaced
            } else if spaced || binary || defer_space {
                out.push(' ');
                defer_space = false
            }
        }
        out.trim().to_owned()
    }
    pub fn convert(&self, s: &str) -> (String, &'static str) {
        if s.len() > 8192 * 3 {
            return (String::new(), input::LONG);
        }
        let normalized = input::normalize(s);
        let warning = match self.validate(&normalized) {
            Ok(msg) => msg,
            Err(input::LONG) => return (String::new(), input::LONG),
            Err(msg) => return (s.to_owned(), msg),
        };
        let (value, unresolved) = self.render(&normalized);
        (
            value.trim().nfc().collect(),
            if warning.is_empty() && unresolved {
                input::SYNTAX
            } else {
                warning
            },
        )
    }
}
mod bridge;
mod parser;
use parser::{Font, Parser};

#[cfg(test)]
mod tests;
