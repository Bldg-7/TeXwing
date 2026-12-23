//! Codes cross the C boundary unchanged. Localized text belongs to the host.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u32)]
pub enum Severity {
    Pending = 0,
    Warning = 1,
    Error = 2,
}

macro_rules! diagnostics {
    ($($kind:ident { $($name:ident => $code:literal),+ $(,)? })+) => {
        #[derive(Debug, Clone, Copy, PartialEq, Eq)]
        pub enum Code { $($($name,)+)+ }
        impl Code {
            pub fn severity(self) -> Severity {
                match self { $($(Self::$name => Severity::$kind,)+)+ }
            }
            pub fn name(self) -> &'static str {
                match self { $($(Self::$name => $code,)+)+ }
            }
        }
    };
}
diagnostics! {
    Pending {
        UnclosedGroup => "unclosed_group", UnclosedIndex => "unclosed_index", IncompleteCommand => "incomplete_command",
        MissingArgument => "missing_argument", UnclosedMath => "unclosed_math",
    }
    Warning {
        Unsupported => "unsupported", UnsupportedSubscript => "unsupported_subscript",
        UnsupportedSuperscript => "unsupported_superscript", UnsupportedAccent => "unsupported_accent",
        UnsupportedAnnotation => "unsupported_annotation", UnsupportedStyle => "unsupported_style",
        UnsupportedCharacter => "unsupported_character",
    }
    Error {
        ExtraBrace => "extra_brace", EmptyArgument => "empty_argument",
        UnknownCommand => "unknown_command", Invalid => "invalid",
        TooLong => "too_long", TooDeep => "too_deep", TooComplex => "too_complex",
    }
}

#[derive(Debug, PartialEq, Eq)]
pub struct Diagnostic {
    pub code: Code,
    pub location: usize,
    pub length: usize,
}
impl Diagnostic {
    pub fn new(code: Code, location: usize, length: usize) -> Self {
        Self {
            code,
            location,
            length,
        }
    }
}

#[derive(Debug, Default, PartialEq, Eq)]
pub struct Conversion {
    pub text: String,
    pub diagnostics: Vec<Diagnostic>,
}
impl Conversion {
    pub fn failure(code: Code) -> Self {
        Self {
            text: String::new(),
            diagnostics: vec![Diagnostic::new(code, 0, 0)],
        }
    }
}
