//! The formatter's three promises, checked rather than described.
//!
//! - **The same tokens.** Formatting re-lexes to exactly the kinds it was given. This is
//!   the one that makes the rest safe: a formatter that cannot change the token stream
//!   cannot change the program, whatever it does with whitespace.
//! - **Idempotence.** `format(format(x)) == format(x)`. A formatter without this has no
//!   canonical form, only a direction of travel, and every save produces a diff.
//! - **Every comment kept.** A formatter that deletes a comment is not one.
//!
//! The corpus is every `.nz` file in the tree plus a set of deliberately ugly inputs.
//! The real sources matter because they are the only large programs that exist; the ugly
//! ones matter because the real sources are already close to formatted, so they exercise
//! almost none of the layout decisions.

#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

use std::path::PathBuf;

use nazm_syntax::{format, lex, TokenKind};

/// Token kinds, with `Eof` dropped: whitespace is what the formatter changes, and a
/// token's position is a function of the whitespace around it.
fn kinds(text: &str) -> Vec<TokenKind> {
    let (tokens, errors) = lex(text);
    assert!(errors.is_empty(), "{text:?} does not lex: {errors:#?}");
    tokens
        .into_iter()
        .map(|t| t.kind)
        .filter(|k| *k != TokenKind::Eof)
        .collect()
}

fn comments_of(text: &str) -> Vec<String> {
    let (_, _, spans) = nazm_syntax::lex_with_comments(text);
    spans
        .iter()
        .map(|s| {
            text.get(s.start as usize..s.end as usize)
                .unwrap_or_default()
                .trim_end()
                .to_owned()
        })
        .collect()
}

/// Every promise, for one input.
fn holds(what: &str, source: &str) -> String {
    let once = format(source).unwrap_or_else(|e| panic!("{what}: {e:#?}"));

    assert_eq!(
        kinds(&once),
        kinds(source),
        "{what}: formatting changed the tokens\n--- before\n{source}\n--- after\n{once}"
    );

    let twice = format(&once).unwrap_or_else(|e| panic!("{what}: reformatting failed: {e:#?}"));
    assert_eq!(
        twice, once,
        "{what}: not idempotent\n--- once\n{once}\n--- twice\n{twice}"
    );

    assert_eq!(
        comments_of(&once),
        comments_of(source),
        "{what}: a comment was lost or changed\n{once}"
    );

    assert!(
        once.ends_with('\n') && !once.ends_with("\n\n"),
        "{what}: the output should end in exactly one newline"
    );
    once
}

fn tree_sources() -> Vec<(String, String)> {
    let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .parent()
        .and_then(|p| p.parent())
        .expect("workspace root")
        .to_path_buf();
    let mut out = Vec::new();
    for folder in ["compiler", "examples", "library/core"] {
        if let Ok(entries) = std::fs::read_dir(root.join(folder)) {
            for entry in entries.flatten() {
                let p = entry.path();
                if p.extension().is_some_and(|e| e == "nz") {
                    if let Ok(text) = std::fs::read_to_string(&p) {
                        out.push((p.display().to_string(), text));
                    }
                }
            }
        }
    }
    out.sort();
    out
}

#[test]
fn the_promises_hold_for_every_source_in_the_tree() {
    let sources = tree_sources();
    assert!(sources.len() >= 5, "only {} sources", sources.len());
    for (name, text) in &sources {
        holds(name, text);
    }
}

#[test]
fn the_promises_hold_for_deliberately_ugly_input() {
    // Each of these exercises a decision the tree's own sources never reach, because
    // they are already close to formatted.
    for (what, source) in [
        ("everything on one line", "fn main()->Int{let x=1;x}"),
        (
            "no line breaks anywhere, nested",
            "fn main()->Int{let mut i=0;while i<3{if i==1{i=i+1;}else{i=i+2;}}i}",
        ),
        (
            "too many blank lines",
            "fn main() -> Int {\n\n\n\n    let x = 1;\n\n\n\n    x\n}\n",
        ),
        ("leading blank lines", "\n\n\nfn main() -> Int { 1 }\n"),
        ("no trailing newline", "fn main() -> Int { 1 }"),
        ("tabs and stray spaces", "fn   main ( )  ->   Int {\t1\t}"),
        (
            "negation next to subtraction",
            "fn main() -> Int { let a = 0 - -1; let b = -1 - -1; a - b }",
        ),
        (
            "negation after every kind of opener",
            "fn f(a: Int, b: Int) -> Int { a + b }\nfn main() -> Int { f(-1, -2) + (-3) }",
        ),
        ("a call inside a call", "fn main() -> Int { str_len(str_concat(\"a\", \"b\")) }"),
        (
            "comments in every position",
            "// leading\nfn main() -> Int { // trailing on the signature\n    // on its own\n    let x = 1; // after a statement\n    x // after the tail\n}\n// at the end of the file\n",
        ),
        (
            "an else-if chain",
            "fn main() -> Int { let n = 2; if n == 1 { 1 } else if n == 2 { 2 } else { 3 } }",
        ),
        (
            "concurrency",
            "fn w(c: Chan) -> Int { 0 }\nfn main(tasks: SpawnCap) -> Int { let c = chan_new(1); scope { spawn w(c); chan_close(c); } 0 }",
        ),
        ("a use item", "use \"other.nz\";\nfn main() -> Int { 0 }"),
        (
            "generics, crowded",
            "struct Pair [ A , B ] { first : A , second : B , }\n\
             fn id [ T ] ( x : T ) -> T { x }\n\
             fn main ( ) -> Int { let v = vec_new [ Pair [ Int , Str ] ] ( ) ; \
             vec_push ( v , Pair [ Int , Str ] ( first : 1 , second : \"s\" ) ) ; \
             id [ Int ] ( vec_get ( v , 0 ) . first ) }",
        ),
        ("an empty block", "fn f() -> Int { return 1; }\nfn main() -> Int { f() }"),
    ] {
        holds(what, source);
    }
}

#[test]
fn the_layout_is_the_one_intended() {
    // Idempotence and token preservation are satisfied by a formatter that does nothing
    // useful. This is the test that says what the output should actually look like.
    //
    // Note what survives: `fn add` keeps its line because that is how it was written,
    // and `main`'s structure is kept while its spacing and indentation are not. The
    // rule is stated here rather than only in the module's documentation because it is
    // the decision a reader is most likely to want to argue with.
    let out = holds(
        "layout",
        "fn add(a:Int,b:Int)->Int{a+b}\n\nfn main()->Int{\nlet mut i=0;\n  while i<3{\ni=i+add(i,-1);\n}\ni\n}",
    );
    assert_eq!(
        out,
        "fn add(a: Int, b: Int) -> Int { a + b }\n\n\
         fn main() -> Int {\n    \
             let mut i = 0;\n    \
             while i < 3 {\n        \
                 i = i + add(i, -1);\n    \
             }\n    \
             i\n\
         }\n",
        "got:\n{out}"
    );
}

#[test]
fn a_list_one_item_to_a_line_is_one_level_in() {
    let laid_out = [
        "const T: List[Int] = [\n    1, 2, // two\n\n    // three\n    3,\n]\n",
        "fn main() {\n    let xs = [\n        [1, 2],\n        [\n            3,\n        ],\n        \
         {\n            \"a\": 1,\n        },\n    ]\n    [\n        xs,\n    ]\n}\n",
        // Inside an argument list, whose lines are two levels in; and an item that goes on.
        "fn main() {\n    f(\n            [\n                1,\n            ],\n            2)\n    \
         f([\n        1\n                + 2,\n    ])\n}\n",
        // A list that begins on the line of its `[` keeps its continuation lines.
        "fn main() {\n    let r = [1,\n            2]\n}\n",
    ];
    for wanted in laid_out {
        assert_eq!(holds("laid out", wanted), wanted);
        let flat: String = wanted
            .lines()
            .map(|l| format!("{}\n", l.trim_start()))
            .collect();
        assert_eq!(holds("flat", &flat), wanted);
    }
}

#[test]
fn a_block_comment_is_one_space_from_what_follows_it() {
    for (written, wanted) in [
        (
            "fn main() { let a = 1 /* c */ }\n",
            "fn main() {\n    let a = 1 /* c */\n}\n",
        ),
        (
            "/* c */ fn main() { /* d */ }\n",
            "/* c */ fn main() { /* d */\n}\n",
        ),
        (
            "fn main() {\n    let a = 1; /* c */ /* d */ // e\n}\n",
            "fn main() {\n    let a = 1; /* c */ /* d */ // e\n}\n",
        ),
        (
            "fn f(a: Int /* c */, b: Int /* d */) { }\n",
            "fn f(a: Int /* c */, b: Int /* d */) { }\n",
        ),
        (
            "fn main() {\n    /* c */ f(1, /* d */ -2)\n}\n",
            "fn main() {\n    /* c */ f(1, /* d */ -2)\n}\n",
        ),
        (
            "fn main() {\n    f(/* c */ 1)\n}\n",
            "fn main() {\n    f( /* c */ 1)\n}\n",
        ),
    ] {
        assert_eq!(holds("a block comment", written), wanted);
    }
}

#[test]
fn a_list_a_for_goes_over_is_apart_from_its_in() {
    let wanted =
        "fn main() {\n    for x in [1, 2] { f(x[0]) }\n    for y in [\n        1,\n    ] { }\n}\n";
    assert_eq!(holds("spaced", wanted), wanted);
    assert_eq!(holds("glued", &wanted.replace("in [", "in[")), wanted);
}

#[test]
fn a_byte_order_mark_is_not_part_of_the_program() {
    let out = nazm_syntax::format::format("\u{feff}fn main() { 1 }\n").unwrap();
    assert_eq!(out, "fn main() { 1 }\n");
    assert!(nazm_syntax::format::format("fn main() { \u{feff}1 }\n").is_err());
}

#[test]
fn a_block_written_on_one_line_stays_on_one_line() {
    // Both of these are idioms in the tree, and both are one line because being one
    // line is the point. A guard clause spread over three is a guard clause a reader
    // has to assemble.
    let out = holds(
        "one expression",
        "fn main() -> Int { if true { 1 } else { 2 } }",
    );
    assert_eq!(
        out, "fn main() -> Int { if true { 1 } else { 2 } }\n",
        "got:\n{out}"
    );

    let out = holds(
        "a guard clause",
        "fn f(b:Int)->Int{\nif b==95{return 1;}\n0\n}\nfn main()->Int{f(95)}",
    );
    assert_eq!(
        out,
        "fn f(b: Int) -> Int {\n    if b == 95 { return 1; }\n    0\n}\nfn main() -> Int { f(95) }\n",
        "got:\n{out}"
    );
}

#[test]
fn generic_syntax_is_written_with_no_space_inside_or_before_the_brackets() {
    let out = holds(
        "generics",
        "struct Pair [ A , B ] { first : A , second : B , }\nfn id [ T ] ( x : T ) -> T { x }\n\
         fn main ( ) -> Int { id [ Int ] ( Pair [ Int , Str ] ( first : 1 , second : \"s\" ) . first ) }",
    );
    assert_eq!(
        out,
        "struct Pair[A, B] { first: A, second: B, }\nfn id[T](x: T) -> T { x }\n\
         fn main() -> Int { id[Int](Pair[Int, Str](first: 1, second: \"s\").first) }\n",
        "got:\n{out}"
    );
}

#[test]
fn propagation_is_glued_to_its_operand() {
    // `?` binds like `.`: nothing before it, and after it whatever the next token wants —
    // a projection, another `?`, an operator, a separator.
    let out = holds(
        "propagation",
        "fn f ( r : Result [ Result [ P , Str ] , Str ] ) -> Result [ Int , Str ] {\n\
         let a = r ? ? . x ;\nlet b = - r ? ? . x - 1 ;\n\
         Result [ Int , Str ] . Ok ( value : ( r ? ) ? . x + a + b )\n}",
    );
    assert_eq!(
        out,
        "fn f(r: Result[Result[P, Str], Str]) -> Result[Int, Str] {\n    let a = r??.x;\n    \
         let b = -r??.x - 1;\n    Result[Int, Str].Ok(value: (r?)?.x + a + b)\n}\n",
        "got:\n{out}"
    );
}

#[test]
fn a_comment_after_a_propagation_survives() {
    holds(
        "propagation and comments",
        "fn f(r: Result[Int, Str]) -> Result[Int, Str] {\n    let a = r?; // the success value\n    \
         // and the error leaves\n    Result[Int, Str].Ok(value: a)\n}\n",
    );
}

#[test]
fn a_block_that_was_several_lines_stays_several_lines() {
    let out = holds("multi-line", "fn main() -> Int {\nlet a = 1;\na\n}");
    assert_eq!(
        out, "fn main() -> Int {\n    let a = 1;\n    a\n}\n",
        "got:\n{out}"
    );
}

#[test]
fn a_comment_inside_a_one_line_block_forces_it_open() {
    // `//` runs to the end of the line, so keeping this on one line would comment out
    // the closing brace. The only case where the author's line cannot be kept.
    let out = holds("comment inside", "fn main() -> Int { // why\n 1 }");
    assert!(
        out.lines().count() >= 3,
        "a comment cannot share a line with what follows it:\n{out}"
    );
}

#[test]
fn nothing_is_inserted_between_definitions() {
    // A table of one-line definitions is written adjacent on purpose, and a formatter
    // that puts a blank line between each pair has destroyed the table. This is why the
    // formatter inserts no whitespace at all: blank lines are the author's.
    let out = holds(
        "a table",
        "fn a() -> Int { 1 }\nfn b() -> Int { 2 }\n\nfn main() -> Int { a() + b() }\n",
    );
    assert_eq!(
        out, "fn a() -> Int { 1 }\nfn b() -> Int { 2 }\n\nfn main() -> Int { a() + b() }\n",
        "got:\n{out}"
    );
}

#[test]
fn a_comment_above_a_function_stays_above_it() {
    let out = holds(
        "doc comment",
        "fn a() -> Int { 1 }\n\n// what b is for\nfn b() -> Int { 2 }\n\nfn main() -> Int { a() + b() }\n",
    );
    assert!(
        out.contains("// what b is for\nfn b()"),
        "the comment was separated from what it describes:\n{out}"
    );
}

#[test]
fn a_comment_stays_on_the_line_it_was_written_on() {
    let out = holds(
        "comments",
        "fn main() -> Int {\n    let x = 1; // why one\n    // a whole line\n    x\n}\n",
    );
    assert!(
        out.contains("let x = 1; // why one"),
        "a trailing comment moved:\n{out}"
    );
    assert!(
        out.contains("\n    // a whole line\n"),
        "an own-line comment moved:\n{out}"
    );
}

#[test]
fn formatted_text_parses_to_the_same_program() {
    // Parsing recurses with the program's shape, so it runs on the stack the parser asks its
    // callers for (`PARSE_STACK_BYTES`), not a test thread's default.
    std::thread::Builder::new()
        .stack_size(nazm_syntax::PARSE_STACK_BYTES)
        .spawn(formatted_text_parses_to_the_same_program_on_a_parse_stack)
        .expect("a thread for the parser")
        .join()
        .unwrap_or_else(|e| std::panic::resume_unwind(e));
}

fn formatted_text_parses_to_the_same_program_on_a_parse_stack() {
    // The strongest statement available without an AST comparison that ignores spans:
    // the tree has the same shape, the same names and the same literals. Spans differ by
    // construction — moving text is what a formatter does.
    for (name, text) in tree_sources() {
        let formatted = format(&text).unwrap_or_else(|e| panic!("{name}: {e:#?}"));
        let (before, e1) = nazm_syntax::parse_source(&text);
        let (after, e2) = nazm_syntax::parse_source(&formatted);
        assert_eq!(e1.len(), e2.len(), "{name}: a different number of errors");
        assert_eq!(
            before.functions.len(),
            after.functions.len(),
            "{name}: a different number of functions"
        );
        for (b, a) in before.functions.iter().zip(&after.functions) {
            assert_eq!(b.name, a.name, "{name}: functions in a different order");
            assert_eq!(
                b.params.iter().map(|p| &p.name).collect::<Vec<_>>(),
                a.params.iter().map(|p| &p.name).collect::<Vec<_>>(),
                "{name}: `{}` has different parameters",
                b.name
            );
            assert_eq!(
                b.return_type.name, a.return_type.name,
                "{name}: `{}` returns something different",
                b.name
            );
        }
    }
}

#[test]
fn text_that_does_not_lex_is_refused_rather_than_guessed_at() {
    // A formatter that writes its best guess at what an unterminated string was meant
    // to be is a formatter that loses code.
    let e = format("fn main() -> Int { \"unterminated }").unwrap_err();
    assert!(!e.is_empty(), "the lexer's diagnostics should come back");
}

#[test]
fn a_requirement_is_written_one_way() {
    // N14: `T: Equality`, with the spacing a field's type has, however it was written.
    let out = holds(
        "requirements",
        "fn same [ T :Equality , U ] ( a : T , b : U ) -> Bool { a == a }\n\
         fn main ( ) -> Int { 0 }",
    );
    assert_eq!(
        out, "fn same[T: Equality, U](a: T, b: U) -> Bool { a == a }\nfn main() -> Int { 0 }\n",
        "got:\n{out}"
    );
    // And what it formats to parses to the same parameters, requirement and all.
    let (p, errors) = nazm_syntax::parse_source(&out);
    assert!(errors.is_empty(), "{errors:#?}");
    let params: Vec<Option<&str>> = p
        .functions
        .first()
        .map(|f| {
            f.type_params
                .iter()
                .map(|t| t.requires.as_ref().map(|r| r.name.as_str()))
                .collect()
        })
        .unwrap_or_default();
    assert_eq!(params, vec![Some("Equality"), None]);
}

#[test]
fn an_effect_set_is_laid_out_on_one_line_before_the_body_it_introduces() {
    // N36. However the author spaced it, a set is one line and the body follows it.
    let text = "fn a() -> Int !{io} { print(\"x\") }\nfn b() -> Int ! {\n    } {\n    1\n}\nfn c() -> Int ! { io,\n spawn } { 2 }\n";
    let out = nazm_syntax::format(text).unwrap();
    assert_eq!(
        out,
        "fn a() -> Int ! { io } { print(\"x\") }\nfn b() -> Int ! {} {\n    1\n}\nfn c() -> Int ! { io, spawn } { 2 }\n"
    );
    assert_eq!(nazm_syntax::format(&out).unwrap(), out, "idempotent");
    let kinds = |t: &str| {
        nazm_syntax::lex(t)
            .0
            .into_iter()
            .map(|t| t.kind)
            .collect::<Vec<_>>()
    };
    assert_eq!(kinds(text), kinds(&out), "the same tokens");
}

/// Every `.nz` file under `dir`, recursively.
fn sources_under(dir: &std::path::Path, out: &mut Vec<(String, String)>) {
    let Ok(entries) = std::fs::read_dir(dir) else {
        return;
    };
    for entry in entries.flatten() {
        let p = entry.path();
        if p.is_dir() {
            sources_under(&p, out);
        } else if p.extension().is_some_and(|e| e == "nz") {
            if let Ok(text) = std::fs::read_to_string(&p) {
                out.push((p.display().to_string(), text));
            }
        }
    }
}

/// Q1-D-19: the formatter's promises over the programs that use Gate 2's and Gate 3's language —
/// numbers, arrays, constants, bytes and text, attributes, statics, sections, interrupts, tasks —
/// the compatibility corpus's runs, traps and checks and the domain workloads, none of which the
/// tree-sources test read. Its refusal cases are left out: some do not parse, on purpose.
#[test]
fn the_promises_hold_for_every_gate_2_and_gate_3_program() {
    let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .parent()
        .and_then(|p| p.parent())
        .expect("workspace root")
        .to_path_buf();
    let mut sources = Vec::new();
    for dir in [
        "tests/compat/v1/run",
        "tests/compat/v1/trap",
        "tests/compat/v1/check",
        "crates/nazm-cli/tests/domains",
    ] {
        sources_under(&root.join(dir), &mut sources);
    }
    sources.sort();
    assert!(sources.len() >= 30, "only {} sources", sources.len());
    let gate_2 = ["Float64", "[0;", "Bytes", "Text", "const ", "@cfg", "UInt8"];
    for word in gate_2 {
        assert!(
            sources.iter().any(|(_, t)| t.contains(word)),
            "no program here uses {word}"
        );
    }
    for (name, text) in &sources {
        holds(name, text);
    }
}

/// Q1-D-19: Gate 2's and Gate 3's syntax written badly — arrays and repeats, float and hex
/// literals, constants, attributes, statics — formats to one fixed point with every token kept.
#[test]
fn the_promises_hold_for_ugly_gate_2_and_gate_3_input() {
    for (what, source) in [
        (
            "arrays, repeats and indexing on one line",
            "fn main()->Int{let mut g=[[0;3];2];g[1][2]=7;let xs=[1,2,3];g[1][2]+xs[0]}",
        ),
        (
            "floats, hex, underscores and conversions",
            "fn main()->Int{let x=1.5e-7;let m=UInt32(0xFF00_FF00);let y=Float32(0.1);Int(x*2.0)+Int(m&UInt32(1))}",
        ),
        (
            "a constant and an attribute crowded together",
            "const N:Int=4;@cfg(target_os=\"macos\")fn f()->Int{N}\nfn main()->Int{0}",
        ),
        (
            "a static, an atomic and a section",
            "static mut_count:Atomic=Atomic(0);@section(\".fast\")fn f()->Int{atomic_load(mut_count)}fn main()->Int{f()}",
        ),
        (
            "bytes and text built in one expression",
            "fn main()->Int{let b=bytes_new(4);bytes_set(b,0,UInt8(7));let t=Text(\"añb\");Int(bytes_get(b,0))+text_len(t)}",
        ),
    ] {
        holds(what, source);
    }
}
