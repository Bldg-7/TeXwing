# Native engine regression tests

Run `bash build.sh` at the repository root, or run this suite alone on macOS with Xcode and Rust.

```sh
cargo build --locked --release --manifest-path Native/Cargo.toml --target-dir .build/parity
bash Tests/NativeParity/run.sh .build/parity/release/libtexwing_core.a --verbose
```

The runner links the app’s Swift adapter and Rust static library. It runs in a temporary directory with operator spacing enabled. It never installs or launches the app. Without `--verbose`, failures are limited to five examples per category.

## Reference data

[Fixtures.json](Fixtures.json) preserves the reference results from the [v1.2 comparison suite](https://github.com/Bldg-7/TeXwing/tree/v1.2/Tests/NativeParity). The previous engine provided command metadata, query ordering and conversion text. The v1.2 suite supplied intentional changes to the text, and its native engine supplied diagnostic codes after comparison. Empty stacking commands must return empty text, report `empty_argument` and prevent committing.

Both math and roman styles run the same checks.

- **1,655 conversions** compare UTF-8 bytes and the first diagnostic code. An absent `status` means success, and `pending` means incomplete input. Two overlong inputs are constructed in Swift. Three preview checks also verify that overriding a style leaves the default unchanged.
- **899 hints** check names, insertion text, glyphs, descriptions, rank and ordering. A missing `roman` field means the same text or glyph applies to both styles.
- **924 searches** check the full list of command names in order. The empty query and a single backslash use the complete hint list.

For intentional behavior changes, edit the affected expectations independently of the implementation. Keep the inventory checks in Parity.swift in sync when adding cases. Never regenerate expected results from the engine under test.
