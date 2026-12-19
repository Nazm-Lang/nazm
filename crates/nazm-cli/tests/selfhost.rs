//! The compiler components written in Nazm, checked against the Rust implementation.
//!
//! # Why this is not a demonstration
//!
//! `compiler/lexer.nz` is the first component of the self-hosted compiler, not a sample
//! program. What makes it a component rather than a demonstration is this file: its
//! token stream is compared against `nazm_syntax::lex`, token for token, span for span,
//! over real sources — including **its own source**. A tokeniser that agreed with
//! nothing would be a program that runs, which is a much weaker claim.
//!
//! # What agreement does and does not establish
//!
//! Differential agreement detects **disagreement**. It cannot detect a bug both
//! implementations share, and since the Nazm one was written from the Rust one that is
//! the likely kind. So the cases below include hand-written expectations for the shapes
//! that are easy to get wrong — two-byte operators against their one-byte prefixes,
//! comments against division, keywords against identifiers that start the same way — and
//! the spans are checked, not just the kinds.

#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

mod common;

use std::path::{Path, PathBuf};
use std::process::Command;

const NAZM: &str = env!("CARGO_BIN_EXE_nazm");

fn repo_root() -> PathBuf {
    // `CARGO_MANIFEST_DIR` is `crates/nazm-cli`.
    Path::new(env!("CARGO_MANIFEST_DIR"))
        .parent()
        .and_then(Path::parent)
        .expect("the workspace root")
        .to_path_buf()
}

/// Build `compiler/lexer.nz` once, natively, and return the executable.
fn build_lexer(dir: &Path) -> PathBuf {
    common::require_containment("lexer.nz");
    let source = repo_root().join("compiler/lexer.nz");
    assert!(source.exists(), "{} is missing", source.display());
    let exe = dir.join(crate::common::exe_name("nzlex"));
    let out = Command::new(NAZM)
        .args(["build", source.to_str().unwrap()])
        .arg("-o")
        .arg(&exe)
        .output()
        .expect("run nazm build");
    assert!(
        out.status.success(),
        "the Nazm lexer no longer compiles natively: {}",
        String::from_utf8_lossy(&out.stderr)
    );
    exe
}

/// One token as the comparison sees it: kind, start offset, end offset.
type Tok = (i64, u32, u32);

/// `(kind, start, end)` for each token the Nazm lexer produced.
fn nazm_tokens(exe: &Path, file: &Path) -> Vec<Tok> {
    let out = Command::new(exe)
        .arg(file)
        .output()
        .expect("run the Nazm lexer");
    assert_eq!(
        out.status.code(),
        Some(0),
        "the Nazm lexer failed on {}: {}",
        file.display(),
        String::from_utf8_lossy(&out.stderr)
    );
    let text = String::from_utf8(out.stdout).expect("the lexer's output is ASCII");
    let mut tokens = Vec::new();
    for line in text.lines() {
        if line == "EOF" {
            break;
        }
        let parts: Vec<&str> = line.split(' ').collect();
        let [kind, start, end] = parts.as_slice() else {
            panic!("unexpected output line {line:?}");
        };
        tokens.push((
            kind.parse().expect("kind"),
            start.parse().expect("start"),
            end.parse().expect("end"),
        ));
    }
    tokens
}

/// The same, from the Rust lexer, with kinds mapped into the Nazm lexer's numbering.
///
/// The mapping lives here, in one place, and is exhaustive on purpose: a token kind
/// added to the language fails to compile this function rather than silently becoming
/// "some other kind" in the comparison.
fn rust_tokens(source: &str) -> Vec<Tok> {
    use nazm_core::__syntax::TokenKind as T;
    let (tokens, errors) = nazm_core::__syntax::lex(source);
    assert!(
        errors.is_empty(),
        "the reference lexer objected: {errors:#?}"
    );
    tokens
        .iter()
        .filter_map(|t| {
            let kind = match &t.kind {
                T::Int(_) | T::IntTooLarge(_) => 1,
                // Gate 2's numbers and bit operators, outside the Nazm-written compiler's
                // subset; no source this test reads writes one.
                T::Float(_) => 60,
                T::Amp => 61,
                T::Pipe => 62,
                T::Caret => 63,
                T::Tilde => 64,
                T::Shl => 65,
                T::Shr => 66,
                // `@` (Gate 2), which the Nazm-written lexer refuses as an unknown byte; no source
                // this test reads writes one.
                T::At => 67,
                // `..` (R1a), between a `for` range's bounds — outside the Nazm-written
                // compiler's subset until R2; no source this test reads writes one.
                T::DotDot => 68,
                // Compound assignment (R1, 5b.12), outside the Nazm-written compiler's subset
                // until R2; no source this test reads writes one.
                T::PlusEq
                | T::MinusEq
                | T::StarEq
                | T::SlashEq
                | T::PercentEq
                | T::AmpEq
                | T::PipeEq
                | T::CaretEq
                | T::ShlEq
                | T::ShrEq => 70,
                T::Str(_) => 2,
                // An interpolated string (L4), outside the Nazm-written compiler's subset until R2.
                T::FStr(_) => 69,
                T::Ident(_) => 3,
                T::Fn => 10,
                T::Let => 11,
                T::If => 12,
                T::Else => 13,
                T::True => 14,
                T::False => 15,
                T::Mut => 16,
                T::While => 17,
                T::Break => 18,
                T::Continue => 19,
                T::Return => 20,
                T::Use => 21,
                T::Scope => 22,
                T::Spawn => 23,
                T::Pub => 24,
                T::Struct => 25,
                T::Enum => 26,
                T::Match => 27,
                T::LParen => 30,
                T::RParen => 31,
                T::LBrace => 32,
                T::RBrace => 33,
                T::Comma => 34,
                T::Colon => 35,
                T::Semi => 36,
                T::Arrow => 37,
                T::Eq => 38,
                T::Dot => 39,
                T::Plus => 40,
                T::Minus => 41,
                T::Star => 42,
                T::Slash => 43,
                T::Percent => 44,
                T::EqEq => 45,
                T::NotEq => 46,
                T::Lt => 47,
                T::LtEq => 48,
                T::Gt => 49,
                T::GtEq => 50,
                T::FatArrow => 51,
                T::LBracket => 52,
                T::RBracket => 53,
                T::Question => 54,
                // An effect set's `!` (N36; the Nazm-written lexer's since N102).
                T::Bang => 55,
                // `&&` and `||` (N49), which the Nazm-written lexer refuses by name; no source
                // this test reads writes one.
                T::AmpAmp => 56,
                T::PipePipe => 57,
                // `::` (N49), which the Nazm-written lexer refuses by name.
                T::ColonColon => 58,
                // `trait` and `impl` (N78; keywords to the Nazm-written lexer since N102).
                T::Trait => 28,
                T::Impl => 29,
                // The Rust lexer emits a final `Eof`; the Nazm one prints `EOF` and
                // stops, so there is nothing to compare.
                T::Eof => return None,
            };
            Some((kind, t.span.start, t.span.end))
        })
        .collect()
}

#[test]
fn the_nazm_lexer_agrees_with_the_reference_on_every_source_in_the_tree() {
    let dir = tempfile::tempdir().expect("tempdir");
    let exe = build_lexer(dir.path());
    let root = repo_root();

    // Its own source first — the largest and most varied `.nz` file there is, and the
    // one a self-hosting claim will eventually rest on.
    let mut files = Vec::new();
    for folder in ["compiler", "examples", "corpus"] {
        let path = root.join(folder);
        if let Ok(entries) = std::fs::read_dir(&path) {
            for entry in entries.flatten() {
                let p = entry.path();
                if p.extension().is_some_and(|e| e == "nz") {
                    files.push(p);
                }
            }
        }
    }
    assert!(!files.is_empty(), "no sources to compare against");

    let mut compared = 0usize;
    for file in &files {
        let source = std::fs::read_to_string(file).expect("read");
        let theirs = rust_tokens(&source);
        let ours = nazm_tokens(&exe, file);
        assert_eq!(
            ours.len(),
            theirs.len(),
            "{}: {} tokens from Nazm, {} from the reference",
            file.display(),
            ours.len(),
            theirs.len()
        );
        for (i, (a, b)) in ours.iter().zip(&theirs).enumerate() {
            assert_eq!(
                a,
                b,
                "{} token {i}: Nazm produced {a:?}, the reference {b:?}",
                file.display()
            );
        }
        compared += ours.len();
    }
    assert!(
        compared > 1500,
        "only {compared} tokens compared — too few to mean much"
    );
}

#[test]
fn the_shapes_that_are_easy_to_get_wrong_are_checked_by_hand() {
    // Differential agreement is satisfied by a shared bug, and the Nazm lexer was
    // written from the Rust one. These expectations are written from `docs/user/spec.md`.
    let dir = tempfile::tempdir().expect("tempdir");
    let exe = build_lexer(dir.path());

    let cases: &[(&str, &[Tok])] = &[
        // A two-byte operator against its one-byte prefix, both ways round.
        ("a == b", &[(3, 0, 1), (45, 2, 4), (3, 5, 6)]),
        ("a = b", &[(3, 0, 1), (38, 2, 3), (3, 4, 5)]),
        ("a <= b", &[(3, 0, 1), (48, 2, 4), (3, 5, 6)]),
        ("a < b", &[(3, 0, 1), (47, 2, 3), (3, 4, 5)]),
        ("-> -", &[(37, 0, 2), (41, 3, 4)]),
        // A comment against division: the second byte decides.
        ("1 / 2", &[(1, 0, 1), (43, 2, 3), (1, 4, 5)]),
        ("1 // 2", &[(1, 0, 1)]),
        ("1 // c\n2", &[(1, 0, 1), (1, 7, 8)]),
        // A keyword against an identifier that begins with one.
        ("if ifx", &[(12, 0, 2), (3, 3, 6)]),
        ("return returns", &[(20, 0, 6), (3, 7, 14)]),
        ("mutable", &[(3, 0, 7)]),
        // Digit separators are part of the token.
        ("1_000", &[(1, 0, 5)]),
        // A string's span covers its quotes; its text does not.
        ("\"ab\"", &[(2, 0, 4)]),
        ("\"\"", &[(2, 0, 2)]),
        // Multi-byte UTF-8 inside a string stays byte-counted.
        ("\"é\"", &[(2, 0, 4)]),
    ];

    for (source, expected) in cases {
        let file = dir.path().join("case.nz");
        std::fs::write(&file, source).expect("write");
        let ours = nazm_tokens(&exe, &file);
        assert_eq!(&ours[..], *expected, "source {source:?}");
        // And the reference agrees with the same hand-written expectation, so neither
        // implementation is being graded against the other alone.
        assert_eq!(&rust_tokens(source)[..], *expected, "reference, {source:?}");
    }
}

#[test]
fn a_lexing_error_is_located_and_stops_the_program() {
    let dir = tempfile::tempdir().expect("tempdir");
    let exe = build_lexer(dir.path());

    for (source, code, offset) in [
        ("fn main() { $ }", "N0001", 12),
        ("let s = \"open", "N0002", 8),
        ("let s = \"open\nlet t = 1;", "N0002", 8),
    ] {
        let file = dir.path().join("bad.nz");
        std::fs::write(&file, source).expect("write");
        let (status, _, stderr) = run_stage(&exe, &file);
        assert_eq!(status, Some(1), "{source:?}");
        assert!(stderr.contains(code), "{source:?}: {stderr}");
        assert!(
            stderr.contains(&format!("at {offset}")),
            "{source:?}: expected offset {offset} in {stderr}"
        );
        // The reference reports the same code for the same source, which is what makes
        // the offset above a shared claim rather than this lexer's opinion.
        let (_, errors) = nazm_core::__syntax::lex(source);
        assert!(
            errors.iter().any(|d| d.code.as_str() == code),
            "{source:?}: the reference did not report {code}: {errors:#?}"
        );
    }
}

// ---------------------------------------------------------------------------
// The syntax-tree comparison format
//
// A tree is compared as a **post-order dump with explicit arity**: one line per node,
// `kind|arity|start|end|text`, children first. Post-order plus arity is a complete and
// unambiguous encoding — a reader can rebuild the tree from it — so agreement on the
// dump is agreement on the tree, without either side needing to expose node indices or
// agree on how an arena is laid out.
//
// This function is the **specification** the Nazm parser is written against, and it is
// exhaustive on every syntax enum for the same reason the token mapping is: a node kind
// added to the language fails to compile here rather than quietly matching a wildcard.
// ---------------------------------------------------------------------------

fn dump_program(p: &nazm_core::__syntax::Program) -> String {
    let mut out = String::new();
    // **Source order**, across both lists. The Nazm parser appends to one arena as it
    // reads, so its items come out interleaved; the reference keeps functions and records
    // apart and has to be sorted back. Sorting by where each item was written is what both
    // parsers actually see, so it is the honest reconstruction rather than a convention
    // the two agreed on.
    enum Item<'a> {
        Fn(&'a nazm_core::__syntax::Function),
        Record(&'a nazm_core::__syntax::Record),
        Enum(&'a nazm_core::__syntax::Enum),
    }
    let mut items: Vec<(u32, Item<'_>)> = Vec::new();
    for f in &p.functions {
        items.push((f.span.start, Item::Fn(f)));
    }
    for r in &p.records {
        items.push((r.span.start, Item::Record(r)));
    }
    for e in &p.enums {
        items.push((e.span.start, Item::Enum(e)));
    }
    items.sort_by_key(|(at, _)| *at);
    for (_, item) in &items {
        match item {
            Item::Fn(f) => dump_function(f, &mut out),
            Item::Record(r) => dump_record(r, &mut out),
            Item::Enum(e) => dump_enum(e, &mut out),
        }
    }
    push_node(&mut out, "program", items.len(), 0, 0, "");
    out
}

/// A written type as the Nazm parser's node text carries it (`compiler/parse.nz`, *types,
/// as the text a node carries*): its name alone when it has no arguments, and otherwise
/// every name with its offset and every `]` with the offset just past it.
fn type_text(t: &nazm_core::__syntax::TypeName) -> String {
    if t.args.is_none() {
        return t.name.clone();
    }
    positional(t)
}

fn positional(t: &nazm_core::__syntax::TypeName) -> String {
    let mut s = format!("{}@{}", t.name, t.name_span.start);
    if let Some(args) = &t.args {
        let inner: Vec<String> = args.iter().map(positional).collect();
        s.push_str(&format!("[{}]@{}", inner.join(","), t.span.end));
    }
    s
}

/// Type arguments written after a name in an expression: `[Int@9]`, without the list's
/// own closing offset — a diagnostic about them points at the name they follow.
fn type_args_text(args: Option<&Vec<nazm_core::__syntax::TypeName>>) -> String {
    match args {
        None => String::new(),
        Some(a) => format!(
            "[{}]",
            a.iter().map(positional).collect::<Vec<_>>().join(",")
        ),
    }
}

/// Declared type parameters: `[A@7,B@10]`, or nothing.
fn type_params_text(params: &[nazm_core::__syntax::TypeParam]) -> String {
    if params.is_empty() {
        return String::new();
    }
    let inner: Vec<String> = params
        .iter()
        .map(|p| match &p.requires {
            // N14: a requirement rides after the parameter's position, as `T@5=Equality@8`.
            Some(r) => format!("{}@{}={}@{}", p.name, p.span.start, r.name, r.span.start),
            None => format!("{}@{}", p.name, p.span.start),
        })
        .collect();
    format!("[{}]", inner.join(","))
}

fn dump_record(r: &nazm_core::__syntax::Record, out: &mut String) {
    for f in &r.fields {
        push_node(
            out,
            "structfield",
            0,
            f.span.start,
            f.span.end,
            &format!("{}:{}", f.name, type_text(&f.ty)),
        );
    }
    push_node(
        out,
        "record",
        r.fields.len(),
        r.span.start,
        r.span.end,
        &format!("{}{}", r.name, type_params_text(&r.type_params)),
    );
}

fn dump_enum(e: &nazm_core::__syntax::Enum, out: &mut String) {
    for v in &e.variants {
        for f in &v.fields {
            push_node(
                out,
                "payload",
                0,
                f.span.start,
                f.span.end,
                &format!("{}:{}", f.name, type_text(&f.ty)),
            );
        }
        push_node(
            out,
            "variant",
            v.fields.len(),
            v.span.start,
            v.span.end,
            &v.name,
        );
    }
    push_node(
        out,
        "enum",
        e.variants.len(),
        e.span.start,
        e.span.end,
        &format!("{}{}", e.name, type_params_text(&e.type_params)),
    );
}

fn push_node(out: &mut String, kind: &str, arity: usize, start: u32, end: u32, text: &str) {
    use std::fmt::Write as _;
    let _ = writeln!(out, "{kind}|{arity}|{start}|{end}|{text}");
}

fn dump_function(f: &nazm_core::__syntax::Function, out: &mut String) {
    // What was written: the `out: OutCap` a `main` is given (R1, 5b.1) has no width, and the
    // compiler written in Nazm, which does not give it yet, reads no such parameter.
    let params: Vec<_> = f
        .params
        .iter()
        .filter(|p| p.span.start != p.span.end)
        .collect();
    for p in &params {
        push_node(
            out,
            "param",
            0,
            p.span.start,
            p.span.end,
            &format!("{}:{}", p.name, type_text(&p.ty)),
        );
    }
    let arity = match &f.body {
        Some(b) => {
            dump_block(b, out);
            params.len() + 1
        }
        None => params.len(),
    };
    push_node(
        out,
        "fn",
        arity,
        f.span.start,
        f.span.end,
        // A return type always carries its offset: the `fn` node's span is the whole
        // function, so nothing else says where the type is written.
        &format!(
            "{}{}:{}",
            f.name,
            type_params_text(&f.type_params),
            positional(&f.return_type)
        ),
    );
}

fn dump_block(b: &nazm_core::__syntax::Block, out: &mut String) {
    for s in &b.statements {
        dump_stmt(s, out);
    }
    let mut arity = b.statements.len();
    if let Some(t) = &b.tail {
        dump_expr(t, out);
        arity += 1;
    }
    push_node(
        out,
        "block",
        arity,
        b.span.start,
        b.span.end,
        if b.tail.is_some() { "tail" } else { "" },
    );
}

fn dump_stmt(s: &nazm_core::__syntax::Stmt, out: &mut String) {
    use nazm_core::__syntax::Stmt as S;
    match s {
        S::Let(l) => {
            dump_expr(&l.value, out);
            push_node(
                out,
                "let",
                1,
                l.span.start,
                l.span.end,
                &format!("{}:{}", l.name, u8::from(l.mutable)),
            );
        }
        S::Assign(a) => {
            dump_expr(&a.value, out);
            // The place, as the binding's name and the field path it walks — the same
            // text both parsers have to produce, so a path written to one field depth in
            // one parser and another in the other is a difference the dump shows.
            let mut place = a.place.name.clone();
            for f in &a.place.path {
                match f {
                    nazm_core::__syntax::PlaceStep::Field(f) => {
                        place.push('.');
                        place.push_str(&f.name);
                    }
                    // An index (Gate 2), outside the Nazm-written compiler's subset.
                    nazm_core::__syntax::PlaceStep::Index { .. } => place.push_str("[]"),
                }
            }
            push_node(out, "assign", 1, a.span.start, a.span.end, &place);
        }
        S::While(w) => {
            dump_expr(&w.cond, out);
            dump_block(&w.body, out);
            push_node(out, "while", 2, w.span.start, w.span.end, "");
        }
        // A `for` loop (R1a), outside the Nazm-written compiler's subset until R2: no source
        // this test reads writes one, so the shape here is only the Rust parser's.
        S::For(f) => {
            for e in f.iter.exprs() {
                dump_expr(e, out);
            }
            dump_block(&f.body, out);
            let arity = f.iter.exprs().len() + 1;
            push_node(out, "for", arity, f.span.start, f.span.end, &f.name);
        }
        S::Return(r) => {
            dump_expr(&r.value, out);
            push_node(out, "return", 1, r.span.start, r.span.end, "");
        }
        S::Break { span } => push_node(out, "break", 0, span.start, span.end, ""),
        S::Continue { span } => push_node(out, "continue", 0, span.start, span.end, ""),
        S::Expr(e) => {
            dump_expr(e, out);
            push_node(out, "exprstmt", 1, e.span().start, e.span().end, "");
        }
        // The encoding the Nazm parser will have to produce if it ever gains these. It
        // cannot parse them today, so no differential input reaches here — writing the
        // shape down now is what stops the two parsers being specified separately later.
        S::Scope(sc) => {
            dump_block(&sc.body, out);
            push_node(out, "scope", 1, sc.span.start, sc.span.end, "");
        }
        // R1b: the Nazm parser does not carry `defer` until R2, so no differential input has one.
        S::Defer(df) => {
            dump_block(&df.body, out);
            push_node(out, "defer", 1, df.span.start, df.span.end, "");
        }
        S::Spawn(sp) => {
            for a in &sp.args {
                dump_expr(a, out);
            }
            push_node(
                out,
                "spawn",
                sp.args.len(),
                sp.span.start,
                sp.span.end,
                &sp.callee,
            );
        }
    }
}

fn dump_expr(e: &nazm_core::__syntax::Expr, out: &mut String) {
    use nazm_core::__syntax::Expr as E;
    match e {
        E::Int { value, span } => {
            push_node(out, "int", 0, span.start, span.end, &value.to_string())
        }
        E::Bool { value, span } => {
            push_node(out, "bool", 0, span.start, span.end, &value.to_string());
        }
        // Gate 2's arrays, outside the Nazm-written compiler's subset: no agreement corpus holds
        // one.
        E::Array { span, .. } | E::ArrayRepeat { span, .. } | E::Index { span, .. } => {
            push_node(out, "array", 0, span.start, span.end, "");
        }
        // A tuple (L5), outside the Nazm-written compiler's subset until R2.
        E::Tuple { span, .. } => push_node(out, "tuple", 0, span.start, span.end, ""),
        // `print(e)` and `eprint(e)` read as `print(f"{e}")` (R1, 5b.13): the parser's rewrite,
        // whose one hole spans the call's parentheses, around the expression — a hole written in
        // `f"…"` lies inside its literal. The program as written is the expression.
        E::Interp { parts, span }
            if matches!(parts.as_slice(), [nazm_core::__syntax::InterpPart::Hole { span: hole, .. }]
                if hole.start < span.start && hole.end > span.end) =>
        {
            if let [nazm_core::__syntax::InterpPart::Hole { expr, .. }] = parts.as_slice() {
                dump_expr(expr, out);
            }
        }
        // An interpolation (L4), outside the Nazm-written compiler's subset until R2.
        E::Interp { span, .. } => push_node(out, "interp", 0, span.start, span.end, ""),
        // Gate 2's numbers, outside the Nazm-written compiler's subset: no agreement corpus
        // holds one.
        E::WideInt { value, span } => {
            push_node(out, "wide", 0, span.start, span.end, &value.to_string());
        }
        E::Float { text, span } => push_node(out, "float", 0, span.start, span.end, text),
        E::BitNot { operand, span, .. } => {
            dump_expr(operand, out);
            push_node(out, "bitnot", 1, span.start, span.end, "");
        }
        E::Str { value, span } => push_node(out, "str", 0, span.start, span.end, value),
        E::Var { name, span } => push_node(out, "var", 0, span.start, span.end, name),
        // The compiler written in Nazm has no closures (N50): its parser refuses one, so no
        // agreement corpus holds one.
        E::Closure { span, .. } => push_node(out, "closure", 0, span.start, span.end, ""),
        E::Construct {
            ty,
            type_args,
            fields,
            span,
            ..
        } => {
            // Initialisers in the order **written**, each named, because that is the
            // order both parsers must record: it is the order the values are computed in,
            // and a parser that sorted them would have changed the program's meaning.
            for f in fields {
                dump_expr(&f.value, out);
            }
            let names = fields
                .iter()
                .map(|f| f.name.as_str())
                .collect::<Vec<_>>()
                .join(",");
            push_node(
                out,
                "construct",
                fields.len(),
                span.start,
                span.end,
                &format!("{ty}{}({names})", type_args_text(type_args.as_ref())),
            );
        }
        E::Variant {
            ty,
            type_args,
            variant,
            fields,
            span,
            ..
        } => {
            // Initialisers in the order **written**, exactly as a record construction's
            // are, and for the same reason.
            for f in fields {
                dump_expr(&f.value, out);
            }
            let names = fields
                .iter()
                .map(|f| f.name.as_str())
                .collect::<Vec<_>>()
                .join(",");
            push_node(
                out,
                "makevariant",
                fields.len(),
                span.start,
                span.end,
                &format!(
                    "{ty}{}.{variant}({names})",
                    type_args_text(type_args.as_ref())
                ),
            );
        }
        E::Match {
            scrutinee,
            arms,
            span,
            ..
        } => {
            dump_expr(scrutinee, out);
            for a in arms {
                dump_expr(&a.body, out);
                // A plain variant pattern, the subset the compiler written in Nazm parses; any
                // other (R1a) is outside it until R2, and named so a source writing one differs.
                let text = match &a.pattern {
                    nazm_core::__syntax::Pattern::Variant(v) => {
                        let pattern = v
                            .fields
                            .iter()
                            .map(|f| match &f.pattern {
                                nazm_core::__syntax::Pattern::Bind { name, .. } => {
                                    format!("{}:{name}", f.name)
                                }
                                nazm_core::__syntax::Pattern::Wildcard { .. } => {
                                    format!("{}:_", f.name)
                                }
                                _ => format!("{}:<R1a pattern>", f.name),
                            })
                            .collect::<Vec<_>>()
                            .join(",");
                        format!("{}.{}({pattern})", v.ty, v.variant)
                    }
                    _ => "<R1a pattern>".to_owned(),
                };
                push_node(out, "arm", 1, a.span.start, a.span.end, &text);
            }
            push_node(out, "match", arms.len() + 1, span.start, span.end, "");
        }
        E::Field {
            base, name, span, ..
        } => {
            dump_expr(base, out);
            push_node(out, "field", 1, span.start, span.end, name);
        }
        E::Neg { operand, span, .. } => {
            dump_expr(operand, out);
            push_node(out, "neg", 1, span.start, span.end, "");
        }
        // Not in the bootstrap subset (N49); named, so a source that wrote one would differ.
        E::Not { operand, span, .. } => {
            dump_expr(operand, out);
            push_node(out, "not", 1, span.start, span.end, "");
        }
        E::Propagate { operand, span, .. } => {
            dump_expr(operand, out);
            push_node(out, "propagate", 1, span.start, span.end, "");
        }
        E::Binary {
            op, lhs, rhs, span, ..
        } => {
            dump_expr(lhs, out);
            dump_expr(rhs, out);
            push_node(out, "bin", 2, span.start, span.end, op.symbol());
        }
        E::Call {
            callee,
            type_args,
            args,
            span,
            ..
        } => {
            for a in args {
                dump_expr(a, out);
            }
            let named = format!("{callee}{}", type_args_text(type_args.as_ref()));
            push_node(out, "call", args.len(), span.start, span.end, &named);
        }
        E::If {
            cond,
            then_block,
            else_block,
            span,
        } => {
            dump_expr(cond, out);
            dump_block(then_block, out);
            let arity = match else_block {
                Some(b) => {
                    dump_block(b, out);
                    3
                }
                None => 2,
            };
            push_node(out, "if", arity, span.start, span.end, "");
        }
        E::Block(b) => {
            dump_block(b, out);
            push_node(out, "blockexpr", 1, b.span.start, b.span.end, "");
        }
        // A method call (N78), which the compiler written in Nazm does not parse: no source
        // the parity tests read writes one, and the dump says so if one ever does.
        E::MethodCall { span, method, .. } => {
            push_node(out, "method-call", 0, span.start, span.end, method);
        }
    }
}

#[test]
fn the_dump_format_round_trips_the_shapes_it_will_be_used_on() {
    // The comparison format is only as good as its ability to tell two trees apart, so
    // this pins a few dumps by hand before anything is compared against them.
    let (p, errors) = nazm_core::__syntax::parse_source("fn main() -> Int { 1 + 2 * 3 }");
    assert!(errors.is_empty(), "{errors:#?}");
    let dump = dump_program(&p);
    let kinds: Vec<&str> = dump
        .lines()
        .map(|l| l.split('|').next().unwrap_or(""))
        .collect();
    // Post-order: 1, 2, 3, (2*3), (1 + …), block, fn, program.
    assert_eq!(
        kinds,
        vec!["int", "int", "int", "bin", "bin", "block", "fn", "program"],
        "{dump}"
    );
    // Precedence is visible in the shape: the inner `bin` is `*`.
    let ops: Vec<&str> = dump
        .lines()
        .filter(|l| l.starts_with("bin|"))
        .map(|l| l.rsplit('|').next().unwrap_or(""))
        .collect();
    assert_eq!(ops, vec!["*", "+"], "{dump}");

    // Two trees that differ only in grouping must produce different dumps, or the
    // comparison would pass on a parser that ignored precedence.
    let (q, _) = nazm_core::__syntax::parse_source("fn main() -> Int { (1 + 2) * 3 }");
    assert_ne!(dump_program(&q), dump, "the format cannot see grouping");

    // An enum and a `match`, pinned the same way. The arm's pattern travels as text
    // because that is what both parsers record: one span per arm, and the names inside it.
    let (e, errors) = nazm_core::__syntax::parse_source(
        "enum E { A, B(x: Int), }\nfn main() -> Int { match E.A() { E.A() => 1, E.B(x: n) => n, } }",
    );
    assert!(errors.is_empty(), "{errors:#?}");
    let enum_dump = dump_program(&e);
    let enum_kinds: Vec<&str> = enum_dump
        .lines()
        .map(|l| l.split('|').next().unwrap_or(""))
        .collect();
    assert_eq!(
        enum_kinds,
        vec![
            "variant",
            "payload",
            "variant",
            "enum",
            "makevariant",
            "int",
            "arm",
            "var",
            "arm",
            "match",
            "block",
            "fn",
            "program",
        ],
        "{enum_dump}"
    );
    let patterns: Vec<&str> = enum_dump
        .lines()
        .filter(|l| l.starts_with("arm|"))
        .map(|l| l.rsplit('|').next().unwrap_or(""))
        .collect();
    assert_eq!(patterns, vec!["E.A()", "E.B(x:n)"], "{enum_dump}");

    // A discard is not the same pattern as a binding, or the format could not tell a
    // compiler that ignored `_` from one that honoured it.
    let (d, _) = nazm_core::__syntax::parse_source(
        "enum E { A, B(x: Int), }\nfn main() -> Int { match E.A() { E.A() => 1, E.B(x: _) => 0, } }",
    );
    assert_ne!(dump_program(&d), enum_dump, "the format cannot see `_`");
}

/// Build `compiler/parser.nz` natively and return the executable.
fn build_parser(dir: &Path) -> PathBuf {
    common::require_containment("parser.nz");
    let source = repo_root().join("compiler/parser.nz");
    assert!(source.exists(), "{} is missing", source.display());
    let exe = dir.join(crate::common::exe_name("nzparse"));
    let out = Command::new(NAZM)
        .args(["build", source.to_str().unwrap()])
        .arg("-o")
        .arg(&exe)
        .output()
        .expect("run nazm build");
    assert!(
        out.status.success(),
        "the Nazm parser no longer compiles natively: {}",
        String::from_utf8_lossy(&out.stderr)
    );
    exe
}

#[test]
fn the_nazm_parser_produces_the_same_tree_as_the_reference() {
    // Whole expressions, compared as trees rather than as text: precedence,
    // associativity, grouping, unary binding, call arity and every span. A parser that
    // got precedence wrong would produce a differently *shaped* dump, which is why the
    // format encodes shape rather than tokens.
    let dir = tempfile::tempdir().expect("tempdir");
    let exe = build_parser(dir.path());

    let sources = [
        "fn m() -> Int { 1 }",
        "fn m() -> Int { 1 + 2 * 3 }",
        "fn m() -> Int { 1 * 2 + 3 }",
        "fn m() -> Int { (1 + 2) * 3 }",
        "fn m() -> Int { 1 - 2 - 3 }",
        "fn m() -> Int { 1 - (2 - 3) }",
        "fn m() -> Int { 100 / 7 % 3 }",
        "fn m() -> Int { -x }",
        "fn m() -> Int { - -1 }",
        // `Int::MIN`: its magnitude is one greater than `Int::MAX`, so the lexer cannot
        // produce it and the negation has to fold with the literal. If the two parsers
        // disagree here, one of them cannot express the smallest `Int` at all.
        "fn m() -> Int { -9223372036854775808 }",
        "fn m() -> Int { -9223372036854775808 % -1 }",
        "fn m() -> Int { 1 + -2 }",
        "fn m() -> Int { -(1 + 2) }",
        "fn m() -> Bool { a < b == c }",
        "fn m() -> Bool { 1 < 2 }",
        "fn m() -> Bool { true != false }",
        "fn m() -> Int { f() }",
        "fn m() -> Int { f(1) }",
        "fn m() -> Int { f(1, 2) }",
        "fn m() -> Int { f(g(1), 2 * 3, -4) }",
        "fn m() -> Int { f(g(h(1))) }",
        "fn m() -> Str { \"hello\" }",
        "fn m(x: Int) -> Bool { true }",
        "fn m(a: Int, b: Str) -> Str { b }",
        "fn one() -> Int { 1 }\nfn two() -> Int { one() + one() }",
        "use \"other.nz\";\nfn m() -> Int { 1 }",
        // Statements, `while`, and nested blocks.
        "fn m() -> Int { let x = 1; x }",
        "fn m() -> Int { let mut x = 1; x = 2; x }",
        "fn m() -> Int { let mut i = 0; while i < 3 { i = i + 1; } i }",
        "fn m() -> Int { let mut i = 0; while i < 3 { break; } i }",
        "fn m() -> Int { let mut i = 0; while i < 3 { i = i + 1; continue; } i }",
        "fn m() -> Int { return 1; }",
        "fn m() -> Int { f(1); 2 }",
        "fn m() -> Int { let mut i = 0; while i < 2 { let mut j = 0; while j < 2 { j = j + 1; } i = i + 1; } i }",
        // An empty body is valid *syntax* — the checker is what rejects it, which is the
        // frontend-validity/backend-coverage split the project keeps everywhere else.
        "fn m() -> Int { }",
        // `if`: the one construct that suspends an expression part-way to parse a block.
        "fn m() -> Int { if true { 1 } else { 2 } }",
        "fn m() -> Int { if true { 1 } }",
        "fn m(x: Int) -> Int { if x > 0 { 1 } else { 0 - 1 } }",
        "fn m() -> Int { let x = if true { 1 } else { 2 }; x }",
        // An expression suspended at an `if`'s block, where the block assigns, and then
        // resumed. The Nazm parser keeps a stack of operator-stack floors, one per
        // pending expression, and reads its top when it resumes — so a statement that
        // pushes more floors than it pops leaves a stale one on top for exactly this
        // shape. Nothing else in this list suspends an expression *across* an
        // assignment.
        "fn m() -> Int { let mut a = 0; let x = if true { a = 5; a } else { 3 }; x + a }",
        "fn m() -> Int { let x = if true { let mut y = 1; y = 2; y } else { 3 }; x }",
        "fn m(c: Bool) -> Int { let mut a = 1; let x = if c { a = a + 1; a } else { a = a * 2; a }; x + a }",
        // The same shape with an operator already pending when the `if` suspends: the
        // `+` sits on the operator stack *below* the `if`'s sentinel, so a floor that
        // came back too high would leave it unpopped and reassociate the expression.
        "fn m() -> Int { let mut a = 0; let x = 1 + if true { a = 5; a } else { 3 }; x + a }",
        "fn m(c: Bool) -> Int { let mut a = 2; let x = 1 + 2 * if c { a = 3; a } else { 4 } - 5; x + a }",
        // Structured concurrency. `scope` is a statement whose one child is its block;
        // `spawn` is a call node with the callee as its text and its arguments as its
        // children, spanning from the keyword to the `;`. The shapes are the ones
        // `dump_stmt` above writes down.
        "fn m() -> Int { scope { } 0 }",
        "fn w() -> Int { 0 }\nfn m() -> Int { scope { spawn w(); } 0 }",
        "fn w(a: Int, b: Int) -> Int { a + b }\nfn m() -> Int { scope { spawn w(1, 2 + 3); } 0 }",
        "fn w(c: Chan) -> Int { 0 }\nfn m() -> Int { let c = chan_new(1); scope { spawn w(c); spawn w(c); } 0 }",
        "fn w() -> Int { 0 }\nfn m() -> Int { scope { scope { spawn w(); } spawn w(); } 0 }",
        "fn w(n: Int) -> Int { n }\nfn m() -> Int { let mut i = 0; scope { while i < 3 { spawn w(i); i = i + 1; } } i }",
        "fn m(s: Int) -> Int { s + if s > 0 { 1 } else { 0 } }",
        "fn m() -> Int { f(if true { 1 } else { 2 }) }",
        "fn m() -> Int { f(1, if true { 2 } else { 3 }, 4) }",
        "fn m() -> Int { if true { if false { 1 } else { 2 } } else { 3 } }",
        "fn m() -> Int { if if true { false } else { true } { 1 } else { 2 } }",
        "fn m() -> Int { let mut i = 0; while i < 3 { if i == 1 { i = 9; } i = i + 1; } i }",
        "fn m() -> Int { let mut i = 0; while i < 3 { if i == 1 { break; } else { continue; } } i }",
        "fn m(x: Int) -> Int { return if x > 0 { 1 } else { 2 }; }",
        "fn m(x: Int) -> Int { let mut y = 0; y = if x > 0 { 1 } else { 2 }; y }",
        "fn m(x: Int) -> Int { let mut i = 0; while if i < x { true } else { false } { i = i + 1; } i }",
        "fn m() -> Int { (if true { 1 } else { 2 }) * 3 }",
        "fn m() -> Int { -if true { 1 } else { 2 } }",
        "fn total(n: Int) -> Int {\n    let mut i = 0;\n    let mut s = 0;\n    while i < n {\n        s = s + i;\n        i = i + 1;\n    }\n    return s;\n}\n",
        // N11: type parameters on every kind of declaration, applied types in every
        // position a type is written, and type arguments after a name in an expression —
        // including an empty list, which parses and is the checker's to refuse.
        "struct Pair[A, B] { first: A, second: B, }\nfn m() -> Int { 0 }",
        "enum Maybe[T] { None, Some(value: T), }\nfn m() -> Int { 0 }",
        "fn identity[T](value: T) -> T { value }",
        // N14: a requirement, on one parameter of several, with the spacing varied.
        "fn same[T: Equality, U, V :Equality](a: T, b: U, c: V) -> Bool { a == a }",
        "fn m(p: Pair[Int, Vec[Str]]) -> Vec[Pair[Int, Str]] { f(p) }",
        "struct Box[T] { v: Vec[Maybe[T]], }\nfn m() -> Int { 0 }",
        "fn m() -> Int { identity[Int](7) }",
        "fn m() -> Int { let p = Pair[Int, Str](first: 1, second: \"x\"); p.first }",
        "fn m() -> Int { let x = Maybe[Int].Some(value: 42); let y = Maybe[Int].None(); 0 }",
        "fn m() -> Int { let xs = vec_new[Pair[Int, Vec[Str]]](); vec_len(xs) }",
        "fn m() -> Int { f[](1) + g[Vec[Vec[Int]], Str](2) }",
        "fn m() -> Int { match Maybe[Int].None() { Maybe.None() => 0, Maybe.Some(value: v) => v, } }",
        "fn m() -> Int { h(identity[Str](\"a\"), Box[Int](v: vec_new[Maybe[Int]]())) }",
        // N12: `?` as a postfix beside projection, in any order and any number, binding
        // tighter than negation and than every binary operator.
        "fn m(r: Result[Int, Str]) -> Result[Int, Str] { let a = r?; Result[Int, Str].Ok(value: a) }",
        "fn m() -> Int { -f()?.x + g(h()??, (k()?)?) }",
        "fn m() -> Int { f(1)? * 2 - x?.y.z? }",
        "fn m() -> Int { match load()? { A.B() => 1, A.C(v: v) => v?, } }",
        // N12.1: a block where an expression is — an arm, an initialiser, an argument, an
        // operand, a statement — which is `block` wrapped in `blockexpr`, as the dump above
        // writes the reference's `Expr::Block`.
        "fn m() -> Int { { 1 } }",
        "fn m() -> Int { let x = { let a = 2; a * 3 }; x }",
        "fn m() -> Int { f({ 1 }, { let b = 2; b }) + { 3 } * -{ 4 } }",
        "fn m() -> Int { match o { A.B() => { let x = 1; x }, A.C(v: v) => { v }, } }",
        "fn m() -> Int { match o { A.B() => { return 1; }, A.C(v: v) => v, } }",
        "fn m() -> Int { let mut x = 0; { x = 1; } { let y = 2; x = y; } x }",
        "fn m() -> Int { P(a: { 1 }, b: E.V(c: { let d = 2; d })).a }",
        "fn m() -> Int { ({ r })?.x + { { 5 } } }",
        "fn m() -> Int { if { true } { { 1 } } else { 2 } }",
        "fn m() -> Int { while { false } { { break; } } 0 }",
    ];

    for source in sources {
        let file = dir.path().join("case.nz");
        std::fs::write(&file, source).expect("write");
        let (status, text, stderr) = run_stage(&exe, &file);
        assert_eq!(
            status,
            Some(0),
            "the Nazm parser failed on {source:?}: {stderr}"
        );
        // The driver prints the node count as `main`'s value; the dump is everything
        // before it.
        let ours: String = text
            .lines()
            .filter(|l| l.contains('|'))
            .map(|l| format!("{l}\n"))
            .collect();

        let (program, errors) = nazm_core::__syntax::parse_source(source);
        assert!(errors.is_empty(), "{source:?}: {errors:#?}");
        let theirs = dump_program(&program);

        assert_eq!(ours, theirs, "trees differ for {source:?}");
    }
}

#[test]
fn the_nazm_parser_agrees_with_the_reference_on_every_source_in_the_tree() {
    // The reference parses whole files, recursing with their shape: on the stack the parser
    // documents (`PARSE_STACK_BYTES`), not a test thread's default.
    std::thread::Builder::new()
        .stack_size(nazm_core::__syntax::PARSE_STACK_BYTES)
        .spawn(the_nazm_parser_agrees_on_a_parse_stack)
        .expect("a thread for the parser")
        .join()
        .unwrap_or_else(|e| std::panic::resume_unwind(e));
}

fn the_nazm_parser_agrees_on_a_parse_stack() {
    // The real test of a parser: whole files, including its own source and the
    // tokeniser's — the largest and most varied Nazm programs that exist.
    let dir = tempfile::tempdir().expect("tempdir");
    let exe = build_parser(dir.path());
    let root = repo_root();

    let mut files = Vec::new();
    for folder in ["compiler", "examples", "library/core"] {
        if let Ok(entries) = std::fs::read_dir(root.join(folder)) {
            for entry in entries.flatten() {
                let p = entry.path();
                if p.extension().is_some_and(|e| e == "nz") {
                    files.push(p);
                }
            }
        }
    }
    files.sort();
    assert!(files.len() >= 5, "only {} sources found", files.len());

    let mut nodes = 0usize;
    for file in &files {
        let source = std::fs::read_to_string(file).expect("read");
        let (program, errors) = nazm_core::__syntax::parse_source(&source);
        assert!(errors.is_empty(), "{}: {errors:#?}", file.display());
        let theirs = dump_program(&program);

        // `scope` and `spawn` are no longer skipped or asserted to be refused here: the
        // Nazm parser handles them, and `examples/worker-pool.nz` is compared tree for
        // tree like every other file. The checker is a separate question — see
        // `the_nazm_checker_agrees_with_the_reference_on_names_and_types`.
        let (status, text, stderr) = run_stage(&exe, file);
        assert_eq!(
            status,
            Some(0),
            "the Nazm parser failed on {}: {stderr}",
            file.display()
        );
        let ours: String = text
            .lines()
            .filter(|l| l.contains('|'))
            .map(|l| format!("{l}\n"))
            .collect();

        // Compared line by line so a failure names the node rather than printing two
        // thousand-line dumps.
        for (n, (a, b)) in ours.lines().zip(theirs.lines()).enumerate() {
            assert_eq!(a, b, "{}: node {n}", file.display());
        }
        assert_eq!(
            ours.lines().count(),
            theirs.lines().count(),
            "{}: different number of nodes",
            file.display()
        );
        nodes += theirs.lines().count();
    }
    assert!(
        nodes > 2000,
        "only {nodes} nodes compared — too few to mean much"
    );
}

#[test]
fn the_nazm_parser_refuses_what_it_cannot_parse_yet_by_name() {
    // The scope boundary is a *refusal*, not a misparse. A parser that quietly produced
    // some tree for a statement it does not handle would agree with nothing and be
    // discovered much later.
    let dir = tempfile::tempdir().expect("tempdir");
    let exe = build_parser(dir.path());

    for (source, expected) in [
        (
            "fn m() -> Int { enum E { A } 0 }",
            "an enum declared inside a function: not implemented yet",
        ),
        (
            "fn m() -> Int { let mut i = 0; while i < 3 { i = i + 1; }",
            "this block is never closed",
        ),
        // Reported as the unclosed bracket, at the bracket — not as "expected an
        // expression" at the brace, which would be true and useless.
        ("fn m() -> Int { (1 }", "this bracket is never closed"),
        ("fn m() Int { 1 }", "expected `->` and a return type"),
    ] {
        let file = dir.path().join("bad.nz");
        std::fs::write(&file, source).expect("write");
        let (status, _, stderr) = run_stage(&exe, &file);
        assert_eq!(status, Some(1), "{source:?} should be refused");
        assert!(
            stderr.contains(expected),
            "{source:?}: expected {expected:?}, got {stderr}"
        );
        assert!(stderr.contains("parse error at "), "{source:?}: {stderr}");
    }
}

// ---------------------------------------------------------------------------
// Running a generated stage, bounded
//
// The lexer and parser drivers above are generated executables; every run of one goes
// through `run_stage`, under a deadline and an address-space ceiling.
// ---------------------------------------------------------------------------

/// Run a command, killing it if it outlives `limit`.
///
/// Its own copy rather than one shared with `tests/build.rs`: each integration test is a
/// separate binary, and a compiled program that does not terminate would otherwise hang
/// the suite rather than fail it.
/// What the parent will buffer from one stream before it refuses.
///
/// Generous on purpose — the largest IR any test here produces is a few hundred
/// kilobytes — because this is not a budget. It is a refusal to reproduce the
/// 2026-09-21 accumulation bug one level up: `wait_with_output` buffers without limit,
/// and an unbounded stage writing into a pipe is exactly the shape that got us here.
const OUTPUT_CAP: usize = 64 * 1024 * 1024;

/// Runs `cmd` under a wall-clock deadline, draining both pipes while it runs. `None`
/// means the deadline passed first.
///
/// # Both pipes are drained on their own threads, and that is not a nicety
///
/// A child that writes more than the pipe buffer — 64 KiB on Linux — blocks until
/// something reads. A parent that waits for exit *first* and collects afterwards
/// therefore deadlocks, and then reports it as a hang, which is a wrong diagnosis of its
/// own bug. Every compiler stage here writes its output to stdout, so for this suite that
/// is the ordinary case rather than the pathological one.
///
/// # Cleanup
///
/// On the deadline the child is killed and reaped, and both readers are joined — the
/// kill closes the pipes, so they end. A test that leaves a stage running is a test that
/// competes with the next one, which is how ten of them were running at once on
/// 2026-09-21.
fn run_bounded(
    cmd: &mut Command,
    limit: std::time::Duration,
) -> Option<(Option<i32>, String, String)> {
    use std::io::Read;
    use std::process::Stdio;

    fn drain(mut r: impl Read + Send + 'static) -> std::thread::JoinHandle<Vec<u8>> {
        std::thread::spawn(move || {
            let mut buf: Vec<u8> = Vec::new();
            let mut chunk = [0_u8; 8192];
            while let Ok(n) = r.read(&mut chunk) {
                if n == 0 {
                    break;
                }
                let room = OUTPUT_CAP.saturating_sub(buf.len());
                assert!(
                    room > 0,
                    "run_bounded: a child wrote more than {OUTPUT_CAP} bytes to one \
                     stream. Refusing to buffer it: that is the accumulation bug this \
                     suite exists to catch, not something to grow a Vec for."
                );
                buf.extend_from_slice(chunk.get(..n.min(room)).unwrap_or_default());
            }
            buf
        })
    }

    // Its own process group, so the deadline reaches what it started as well: a script's
    // stage, or a stage's program, still holding the pipes would keep both readers — and
    // this function — waiting after the child itself was killed.
    cmd.stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());
    #[cfg(unix)]
    {
        use std::os::unix::process::CommandExt;
        cmd.process_group(0);
    }
    let mut child = cmd.spawn().expect("spawn");
    let out = drain(child.stdout.take().expect("stdout pipe"));
    let err = drain(child.stderr.take().expect("stderr pipe"));

    let start = std::time::Instant::now();
    let finished = loop {
        match child.try_wait().expect("try_wait") {
            Some(status) => break Some(status),
            None if start.elapsed() >= limit => {
                let _ = Command::new("kill")
                    .arg("-KILL")
                    // `--`: procps `kill` (the container's) parses `-<pgid>` after a signal as an
                    // option and signals nothing without it. BSD `kill` accepts both.
                    .arg("--")
                    .arg(format!("-{}", child.id()))
                    .status();
                let _ = child.kill();
                let _ = child.wait();
                break None;
            }
            None => std::thread::sleep(std::time::Duration::from_millis(5)),
        }
    };
    // Joined either way, so nothing is left reading a pipe after the test moves on.
    let stdout = String::from_utf8_lossy(&out.join().expect("stdout reader")).into_owned();
    let stderr = String::from_utf8_lossy(&err.join().expect("stderr reader")).into_owned();
    Some((finished?.code(), stdout, stderr))
}

/// The deadline reaches what the child started, not only the child.
///
/// Found in N12.2, not N12.1: the group kill above was written `kill -KILL -<pgid>`,
/// which BSD `kill` accepts and procps `kill` (the container's, where this suite is
/// authoritative) rejects as a malformed option, so inside the container it signalled
/// nothing. The direct child still died by `child.kill()`, but a grandchild holding the
/// pipe kept both readers waiting until it finished on its own. This test is what would
/// have said so: with the old spelling it takes the grandchild's full sixty seconds.
#[test]
fn a_bounded_run_that_times_out_takes_its_grandchildren_with_it() {
    let dir = tempfile::tempdir().expect("tempdir");
    let pid_file = dir.path().join("grandchild.pid");
    let started = std::time::Instant::now();
    let r = run_bounded(
        Command::new("sh")
            .arg("-c")
            .arg(format!("sleep 60 & echo $! > {}; wait", pid_file.display())),
        std::time::Duration::from_millis(500),
    );
    assert!(r.is_none(), "the deadline must be reported as a deadline");
    assert!(
        started.elapsed() < std::time::Duration::from_secs(20),
        "the readers waited {:?}: the grandchild outlived the deadline and held the pipe",
        started.elapsed()
    );
    let pid = std::fs::read_to_string(&pid_file).expect("the grandchild announced itself");
    let alive = Command::new("ps")
        .args(["-p", pid.trim(), "-o", "stat="])
        .output()
        .map(|o| {
            let s = String::from_utf8_lossy(&o.stdout).trim().to_owned();
            !s.is_empty() && !s.starts_with('Z')
        })
        .unwrap_or(false);
    assert!(!alive, "grandchild {} is still running", pid.trim());
}

/// How long any one stage invocation in this file gets.
const STAGE_LIMIT: std::time::Duration = std::time::Duration::from_secs(120);

/// Runs a **generated** compiler stage — `nzlex` and `nzparse`, compiled from `compiler/*.nz`
/// — under the same ceiling every other generated executable here runs under.
///
/// `Command::output()` gives neither an address-space ceiling nor a deadline. The
/// compiled *programs* in this file have always gone through `bounded_exe`; the stage
/// that compiles them had not, which is backwards: `nzemit` is one of the ten processes
/// that were running when the machine went down, and it is the one whose input is
/// attacker-shaped in the sense that matters here — whatever a test happens to write.
///
/// The Rust `nazm` binary and `clang` are deliberately *not* routed through this. They
/// are trusted build tools in the same class as `cargo`, not artefacts of the thing under
/// test.
///
/// Every stage is also handed the core prelude, which the checker and the emitter load as
/// the module keyed `@core/prelude` in every compilation — the toolchain's source,
/// `library/core/prelude.nz`, named on the command line because it is not the program's.
/// The lexer and parser drivers read one file and ignore the second argument.
fn run_stage(exe: &Path, arg: &Path) -> (Option<i32>, String, String) {
    let core = repo_root().join("library/core/prelude.nz");
    run_bounded(common::bounded_exe(exe).arg(arg).arg(&core), STAGE_LIMIT).unwrap_or_else(|| {
        panic!(
            "{} did not finish within {STAGE_LIMIT:?} on {}",
            exe.display(),
            arg.display()
        )
    })
}
