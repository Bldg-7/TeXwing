# Native engine parity checks

Run from the project root on macOS with Xcode command line tools and Rust.

```sh
cargo build --locked --release --manifest-path Native/Cargo.toml --target-dir .build/parity
Tests/NativeParity/run.sh .build/parity/release/libtexwing_core.a --probe
```

The script links the app's Swift adapter and Rust static library into a test executable. It also compiles a separate copy of the original Swift adapter and creates the JavaScriptCore reference from the vendored MatTalX sources with `Tools/bundle.sh`. The test never launches or installs the app.

- Core checks run in math and roman modes. They compare converted UTF-8 bytes and the presence of a diagnostic, all hint fields and order, and candidate names in search-result order. The inputs include 90 partial and complete keystrokes, 56 benchmark expressions, 50 extended syntax cases, 56 additional realistic formulas and 432 combinations. A difference returns a nonzero exit status.
- Intentional changes such as preserving complete unsupported scripts and annotations are checked against explicit text and diagnostic codes in `revised`. The Rust and Swift tests cover severity, original UTF-16 ranges, localization, and whether the result can be committed.
- `--probe` also reports legacy text differences without changing the exit status. For three empty two-argument stacking commands, the original converter prints the literal word `undefined`. The core suite checks the warning for these commands. The probe reports the string difference separately.
- `--verbose` prints every difference. The default limit is five per category.

Some inputs occur in more than one category. Counts are for regression testing only.
