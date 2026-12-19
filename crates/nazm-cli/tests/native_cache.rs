//! Native object reuse: what is reused, what is not, and what may never be.
//!
//! # The two halves
//!
//! **Precision.** An object is keyed on the bytes handed to the object compiler, so the
//! questions here are about emitted IR rather than about source edits: a dependency's body
//! change, an export nobody calls, a comment that moves a position and a comment that does
//! not. Each has one right answer and the key produces it without a rule being written
//! down.
//!
//! **Safety.** A warm store may not change what a program means, may not bypass a
//! whole-program refusal, and may not survive a change of backend, target or optimisation
//! level. Every test of that shape compares against the same build with `--no-cache`,
//! which is the only reason a compiler needs a way to turn its cache off.

#![allow(
    clippy::unwrap_used,
    clippy::expect_used,
    clippy::panic,
    clippy::indexing_slicing
)]

use std::path::Path;
use std::process::Command;

use serde_json::Value;

const NAZM: &str = env!("CARGO_BIN_EXE_nazm");

/// Write a project, with a marker so every module's identity is measured from its root.
fn project(dir: &Path, files: &[(&str, &str)]) {
    std::fs::write(dir.join("nazm.root"), "").expect("marker");
    for (name, text) in files {
        write(dir, name, text);
    }
}

fn write(dir: &Path, name: &str, text: &str) {
    let path = dir.join(name);
    if let Some(parent) = path.parent() {
        std::fs::create_dir_all(parent).expect("parent");
    }
    std::fs::write(&path, text).expect("write");
}

/// What one build did with the native cache.
#[derive(Debug, PartialEq, Eq, Clone, Copy)]
struct Did {
    units: u64,
    compiled: u64,
    reused: u64,
    rejected: u64,
    stored: u64,
}

/// What one build produced, for the comparisons that are about meaning rather than work.
#[derive(Debug, PartialEq, Eq)]
struct Produced {
    ok: bool,
    stdout: String,
    stderr: String,
}

fn build_in(dir: &Path, root: &str, out: &str, extra: &[&str]) -> (Produced, Option<Did>) {
    build_with(Command::new(NAZM), dir, root, out, extra)
}

fn build_with(
    mut command: Command,
    dir: &Path,
    root: &str,
    out: &str,
    extra: &[&str],
) -> (Produced, Option<Did>) {
    let result = command
        .args(["build", root, "-o", out, "--build-report"])
        .args(extra)
        .current_dir(dir)
        .output()
        .expect("build");
    let stdout = String::from_utf8_lossy(&result.stdout).into_owned();
    let stderr = String::from_utf8_lossy(&result.stderr).into_owned();
    let did = stdout
        .lines()
        .find(|l| l.contains("nazm.build-report/1"))
        .and_then(|l| serde_json::from_str::<Value>(l).ok())
        .map(|v| {
            let n = |name: &str| v["native"][name].as_u64().unwrap_or(u64::MAX);
            Did {
                units: n("units"),
                compiled: n("compiled"),
                reused: n("reused"),
                rejected: n("rejected"),
                stored: n("stored"),
            }
        });
    (
        Produced {
            ok: result.status.success(),
            stdout: stdout
                .lines()
                .filter(|l| !l.contains("nazm.build-report/1"))
                .collect::<Vec<_>>()
                .join("\n"),
            stderr,
        },
        did,
    )
}

/// Build, insisting that it succeeded, and report what it did.
fn build(dir: &Path, root: &str) -> Did {
    let (produced, did) = build_in(dir, root, "prog", &[]);
    assert!(produced.ok, "build failed: {}", produced.stderr);
    did.expect("a report")
}

/// Run a built program.
fn run(dir: &Path, exe: &str) -> Produced {
    let out = Command::new(dir.join(crate::common::exe_name(exe)))
        .current_dir(dir)
        .output()
        .expect("run");
    Produced {
        ok: out.status.success(),
        stdout: String::from_utf8_lossy(&out.stdout).trim().to_owned(),
        stderr: String::from_utf8_lossy(&out.stderr).trim().to_owned(),
    }
}

/// Every emitted unit's IR, by artefact name, from a `--emit-ir` build.
fn emitted(dir: &Path, root: &str, out: &str) -> Vec<(String, String)> {
    let (produced, _) = build_in(dir, root, out, &["--emit-ir"]);
    assert!(produced.ok, "build failed: {}", produced.stderr);
    let mut found = Vec::new();
    for entry in std::fs::read_dir(dir).expect("read dir").flatten() {
        let path = entry.path();
        if path.extension().is_some_and(|x| x == "ll")
            && path
                .file_name()
                .and_then(|n| n.to_str())
                .is_some_and(|n| n.starts_with(&format!("{out}.")))
        {
            let name = path.file_name().unwrap().to_str().unwrap().to_owned();
            found.push((name, std::fs::read_to_string(&path).expect("read")));
        }
    }
    found.sort();
    found
}

/// The one emitted unit that defines something from `module`.
fn unit_of(units: &[(String, String)], module: &str) -> String {
    let want = format!("source_filename = \"{module}\"");
    units
        .iter()
        .find(|(_, ir)| ir.contains(&want))
        .map(|(_, ir)| ir.clone())
        .unwrap_or_else(|| panic!("no unit for {module}"))
}

// ---------------------------------------------------------------------------
// §27, §30: what a rebuild costs
// ---------------------------------------------------------------------------

const A_CALLS_B: &[(&str, &str)] = &[
    (
        "a.nz",
        "use \"b.nz\";\nfn main(out: OutCap) -> Int { print(int_to_str(twice(21))); 0 }\n",
    ),
    (
        "b.nz",
        "pub fn twice(n: Int) -> Int { n * 2 }\nfn helper() -> Int { 1 }\n",
    ),
];

#[test]
fn an_unchanged_rebuild_compiles_nothing() {
    let dir = tempfile::tempdir().expect("tempdir");
    project(dir.path(), A_CALLS_B);

    let cold = build(dir.path(), "a.nz");
    assert_eq!(cold.compiled, cold.units);
    assert_eq!(cold.reused, 0);
    assert_eq!(cold.stored, cold.units);

    let warm = build(dir.path(), "a.nz");
    assert_eq!(
        warm.compiled, 0,
        "a warm build still ran the object compiler"
    );
    assert_eq!(warm.reused, warm.units);
    assert_eq!(warm.stored, 0);
    assert_eq!(warm.rejected, 0);
}

#[test]
fn each_unit_generated_side_by_side_is_given_to_its_own_unit() {
    // The units a cold build generates are generated side by side and gathered in the plan's
    // order. Gathered in any other, each unit's artefact would hold another unit's code: the
    // link would not notice, since it takes every object, but the object cache would file each
    // under the wrong key. The root module is the first unit, its import the second.
    let dir = tempfile::tempdir().expect("tempdir");
    project(dir.path(), A_CALLS_B);
    let units = emitted(dir.path(), "a.nz", "prog");
    let source = |name: &str| {
        let (_, ir) = units
            .iter()
            .find(|(n, _)| n == name)
            .unwrap_or_else(|| panic!("no {name} among {units:?}"));
        ir.lines()
            .find_map(|l| l.strip_prefix("source_filename = "))
            .map(str::to_owned)
    };
    assert_eq!(source("prog.m0.ll").as_deref(), Some("\"a.nz\""));
    assert_eq!(source("prog.m1.ll").as_deref(), Some("\"b.nz\""));
}

#[test]
fn an_unchanged_rebuild_reuses_its_executable_byte_for_byte() {
    // A warm build whose objects and link are those this output was last linked from writes
    // that executable instead of linking again: the same bytes a link writes, as `--no-cache`
    // (which always links) shows. A record whose executable is not the one linked is linked
    // again, not believed.
    let dir = tempfile::tempdir().expect("tempdir");
    project(dir.path(), A_CALLS_B);
    let bytes = |name: &str| {
        std::fs::read(dir.path().join(crate::common::exe_name(name))).expect("the executable")
    };
    build(dir.path(), "a.nz");
    let cold = bytes("prog");
    let records = || {
        std::fs::read_dir(dir.path().join(".nazm/link"))
            .map(|d| d.flatten().count())
            .unwrap_or(0)
    };
    assert_eq!(records(), 2, "the link's executable and its key");
    build(dir.path(), "a.nz");
    assert_eq!(
        bytes("prog"),
        cold,
        "the reused executable is the linked one"
    );
    let (produced, _) = build_in(dir.path(), "a.nz", "prog", &["--no-cache"]);
    assert!(produced.ok, "{}", produced.stderr);
    assert_eq!(bytes("prog"), cold, "a link writes the same bytes");
    assert!(run(dir.path(), "prog").stdout.starts_with("42"));
    // The kept executable damaged: linked again, and the program still the program.
    for entry in std::fs::read_dir(dir.path().join(".nazm/link"))
        .expect("records")
        .flatten()
    {
        if entry.path().extension().is_some_and(|x| x == "exe") {
            std::fs::write(entry.path(), b"not an executable").expect("damage");
        }
    }
    build(dir.path(), "a.nz");
    assert_eq!(bytes("prog"), cold);
    assert!(run(dir.path(), "prog").stdout.starts_with("42"));
    // A changed object is a changed link: the program as it now reads.
    write(
        dir.path(),
        "b.nz",
        "pub fn twice(n: Int) -> Int { n * 3 }\nfn helper() -> Int { 1 }\n",
    );
    build(dir.path(), "a.nz");
    assert!(run(dir.path(), "prog").stdout.starts_with("63"));
}

#[test]
fn a_dependency_body_change_leaves_the_caller_s_object_reusable() {
    // N5 measured this and N6 turns it into behaviour: A's unit names B only through a
    // `declare` and a `call`, so B's implementation is not in it and cannot invalidate it.
    let dir = tempfile::tempdir().expect("tempdir");
    project(dir.path(), A_CALLS_B);
    build(dir.path(), "a.nz");

    write(
        dir.path(),
        "b.nz",
        "pub fn twice(n: Int) -> Int { n + n }\nfn helper() -> Int { 1 }\n",
    );
    let after = build(dir.path(), "a.nz");
    assert_eq!(
        after.compiled, 1,
        "only b.nz's unit should have been compiled"
    );
    assert_eq!(after.reused, after.units - 1);
    // `42` from the `print`, then `0`: the entry wrapper prints what `main` returned.
    assert_eq!(run(dir.path(), "prog").stdout, "420");
}

/// A change that moves **only** the ownership traffic still misses.
///
/// N8 made reclamation part of what a unit's IR says, so the question §54 of that
/// milestone asks is whether a stale object from before such a change can be reused. It
/// cannot, and the reason needs no rule of its own: `ObjectKey` is a digest of the exact
/// `.ll` text `clang -c` is given, so IR that gained a retain is different input and
/// different input is a different key.
///
/// The edit here is chosen to move nothing else. `let b = a;` on a sequence adds one
/// `@nz.arr_retain` and one release and changes no signature, no constant and no call —
/// so anything that reused this object would be reusing one compiled without them.
#[test]
fn a_change_that_moves_only_ownership_still_misses() {
    let dir = tempfile::tempdir().expect("tempdir");
    project(dir.path(), A_CALLS_B);
    // The baseline already uses a sequence, so the *runtime* unit is the same before and
    // after and the only unit that can move is `b.nz`'s.
    write(
        dir.path(),
        "b.nz",
        "pub fn twice(n: Int) -> Int { n * 2 }\n\
         fn helper() -> Int {\n    let a = ints_new();\n    ints_push(a, 1)\n}\n",
    );
    build(dir.path(), "a.nz");

    write(
        dir.path(),
        "b.nz",
        "pub fn twice(n: Int) -> Int { n * 2 }\n\
         fn helper() -> Int {\n    let a = ints_new();\n    let b = a;\n    \
         ints_push(b, 1)\n}\n",
    );
    let after = build(dir.path(), "a.nz");
    assert_eq!(
        after.compiled, 1,
        "the unit whose ownership traffic changed was reused"
    );
    assert_eq!(after.reused, after.units - 1);
    assert_eq!(after.rejected, 0, "a rejection is not the same as a miss");

    // And the IR really does differ in the way the name claims, so the test is about
    // ownership rather than about `b.nz` having changed at all.
    let units = emitted(dir.path(), "a.nz", "prog");
    let b = unit_of(&units, "b.nz");
    assert!(
        b.contains("@nz.arr_retain"),
        "the edit did not add ownership traffic:\n{b}"
    );
}

#[test]
fn an_export_the_caller_never_calls_does_not_invalidate_it() {
    // The test that separates real backend dependency tracking from semantic
    // invalidation: B's `InterfaceHash` moves here, and A's object does not care, because
    // A's IR never mentioned the export that changed.
    let dir = tempfile::tempdir().expect("tempdir");
    project(dir.path(), A_CALLS_B);
    build(dir.path(), "a.nz");

    write(
        dir.path(),
        "b.nz",
        "pub fn twice(n: Int) -> Int { n * 2 }\npub fn unused(n: Int) -> Int { n }\nfn helper() -> Int { 1 }\n",
    );
    let after = build(dir.path(), "a.nz");
    assert_eq!(after.compiled, 1, "an unused export invalidated a caller");
    assert_eq!(after.reused, after.units - 1);
}

#[test]
fn a_called_signature_change_reaches_the_caller_s_own_ir() {
    // The language will not let A keep type-checking while B's exported signature moves,
    // so the two are edited together and the evidence is the emitted IR: A's `declare`
    // and `call` carry B's ABI, which is exactly the dependency that must invalidate it.
    let dir = tempfile::tempdir().expect("tempdir");
    project(dir.path(), A_CALLS_B);
    let before = unit_of(&emitted(dir.path(), "a.nz", "one"), "a.nz");
    assert!(
        before.contains(&format!(
            "declare {} @nz.m.b_2Enz.twice(i64)",
            crate::common::ret("i64")
        )),
        "{before}"
    );

    write(
        dir.path(),
        "b.nz",
        "pub fn twice(n: Int, m: Int) -> Int { n * m }\nfn helper() -> Int { 1 }\n",
    );
    write(
        dir.path(),
        "a.nz",
        "use \"b.nz\";\nfn main(out: OutCap) -> Int { print(int_to_str(twice(21, 2))); 0 }\n",
    );
    let after = unit_of(&emitted(dir.path(), "a.nz", "two"), "a.nz");
    assert!(
        after.contains(&format!(
            "declare {} @nz.m.b_2Enz.twice(i64, i64)",
            crate::common::ret("i64")
        )),
        "{after}"
    );
    assert_ne!(
        before, after,
        "a called ABI change left the caller's IR alone"
    );
}

// ---------------------------------------------------------------------------
// §31: an edit that does not reach the IR
// ---------------------------------------------------------------------------

#[test]
fn a_comment_reuses_the_object_when_it_moves_nothing_the_ir_carries() {
    // A module with no fallible operation emits no position, so nothing in it can move.
    // The semantic cache still misses — the source bytes changed — and that is the point:
    // the two caches are keyed on different things and are allowed to disagree.
    let dir = tempfile::tempdir().expect("tempdir");
    project(
        dir.path(),
        &[
            ("a.nz", "use \"b.nz\";\nfn main() -> Int { id(0) }\n"),
            ("b.nz", "pub fn id(n: Int) -> Int { n }\n"),
        ],
    );
    build(dir.path(), "a.nz");

    write(
        dir.path(),
        "b.nz",
        "// a comment, and nothing else\npub fn id(n: Int) -> Int { n }\n",
    );
    let after = build(dir.path(), "a.nz");
    assert_eq!(after.compiled, 0, "an inert comment recompiled something");
    assert_eq!(after.reused, after.units);
}

#[test]
fn a_comment_recompiles_when_it_moves_a_position_the_ir_carries() {
    // The other outcome, and equally correct. `int_to_str` can fail, so its position is
    // written into the unit as text; a line inserted above it moves that text, so the
    // input to the object compiler is a different input. Nothing special-cases comments.
    let dir = tempfile::tempdir().expect("tempdir");
    project(dir.path(), A_CALLS_B);
    build(dir.path(), "a.nz");

    write(
        dir.path(),
        "a.nz",
        "use \"b.nz\";\n// a comment above the call\nfn main(out: OutCap) -> Int { print(int_to_str(twice(21))); 0 }\n",
    );
    let after = build(dir.path(), "a.nz");
    assert_eq!(after.compiled, 1);
    assert_eq!(after.reused, after.units - 1);
}

// ---------------------------------------------------------------------------
// §42, §43, §44: configuration and backend isolation
// ---------------------------------------------------------------------------

#[test]
fn two_optimisation_levels_do_not_share_objects() {
    let dir = tempfile::tempdir().expect("tempdir");
    project(dir.path(), A_CALLS_B);

    let zero = build(dir.path(), "a.nz");
    assert_eq!(zero.compiled, zero.units);

    let (ok, two) = build_in(dir.path(), "a.nz", "prog2", &["--opt-level", "2"]);
    assert!(ok.ok, "{}", ok.stderr);
    let two = two.expect("a report");
    assert_eq!(
        two.reused, 0,
        "an -O2 build reused an -O0 object, so two configurations share a key"
    );
    assert_eq!(two.compiled, two.units);

    // And each level keeps its own entries: both are warm afterwards.
    assert_eq!(build(dir.path(), "a.nz").compiled, 0);
    let (_, again) = build_in(dir.path(), "a.nz", "prog2", &["--opt-level", "2"]);
    assert_eq!(again.expect("a report").compiled, 0);
}

/// A `clang` on `PATH` that forwards to the real one but calls itself something else.
///
/// Changing the reported identity is the whole of the test: no second toolchain has to be
/// installed, and nothing inside the compiler is reached into. It is the same mechanism a
/// user's `PATH` uses, which is the mechanism the identity is supposed to follow.
fn shimmed(dir: &Path, version: &str) -> Command {
    let real = String::from_utf8_lossy(
        &Command::new("sh")
            .args(["-c", "command -v clang"])
            .output()
            .expect("locate clang")
            .stdout,
    )
    .trim()
    .to_owned();
    let bin = dir.join("shim");
    std::fs::create_dir_all(&bin).expect("mkdir");
    let script = format!(
        "#!/bin/sh\nREAL='{real}'\nfor a in \"$@\"; do\n  if [ \"$a\" = '-###' ]; then\n    \
         err=$(\"$REAL\" \"$@\" 2>&1); code=$?\n    printf '%s\\n' \"$err\" | sed '1s|.*|{version}|' >&2\n    \
         exit $code\n  fi\ndone\nexec \"$REAL\" \"$@\"\n"
    );
    std::fs::write(bin.join("clang"), script).expect("shim");
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt as _;
        std::fs::set_permissions(bin.join("clang"), std::fs::Permissions::from_mode(0o755))
            .expect("chmod");
    }
    let path = std::env::var("PATH").unwrap_or_default();
    let mut c = Command::new(NAZM);
    c.env("PATH", format!("{}:{path}", bin.display()));
    c
}

#[cfg_attr(
    windows,
    ignore = "the shim is a shell script named `clang`; Windows finds a compiler only as an `.exe`, so a script cannot stand in for it"
)]
#[test]
fn a_backend_that_calls_itself_something_else_reuses_nothing() {
    let dir = tempfile::tempdir().expect("tempdir");
    project(dir.path(), A_CALLS_B);
    let cold = build(dir.path(), "a.nz");
    assert_eq!(cold.stored, cold.units);

    let shim = tempfile::tempdir().expect("tempdir");
    let (ok, did) = build_with(
        shimmed(shim.path(), "Pretend clang version 0.0.0"),
        dir.path(),
        "a.nz",
        "prog",
        &[],
    );
    assert!(ok.ok, "{}", ok.stderr);
    let did = did.expect("a report");
    assert_eq!(
        did.reused, 0,
        "another backend's objects were reused, so the identity is not in the key"
    );
    assert_eq!(did.compiled, did.units);

    // The first backend's entries are untouched, so its next build is still warm.
    assert_eq!(build(dir.path(), "a.nz").compiled, 0);
}

// ---------------------------------------------------------------------------
// §33, §34: identity that does not depend on where or from what
// ---------------------------------------------------------------------------

#[test]
fn two_checkouts_of_one_project_share_objects() {
    // Nothing about where a checkout sits reaches the emitted IR, and nothing about it
    // reaches the resolved codegen configuration, so the work done in one is reused in
    // the other. They share a store here only because they must be made to: the default
    // store lives beside the project, which is the point of it.
    let shared = tempfile::tempdir().expect("tempdir");
    let a = tempfile::tempdir().expect("tempdir");
    let b = tempfile::tempdir().expect("tempdir");
    project(a.path(), A_CALLS_B);
    project(b.path(), A_CALLS_B);

    let with_shared = |dir: &Path| {
        let mut c = Command::new(NAZM);
        c.env("NAZM_CACHE_DIR", shared.path());
        let (ok, did) = build_with(c, dir, "a.nz", "prog", &[]);
        assert!(ok.ok, "{}", ok.stderr);
        did.expect("a report")
    };

    let first = with_shared(a.path());
    assert_eq!(first.compiled, first.units);
    let second = with_shared(b.path());
    assert_eq!(
        second.compiled, 0,
        "a different directory should not be a different program"
    );
    assert_eq!(second.reused, second.units);
}

const TWO_ROOTS: &[(&str, &str)] = &[
    (
        "app.nz",
        "use \"lib/common.nz\";\nfn main() -> Int { shared(1) }\n",
    ),
    (
        "tool/run.nz",
        "use \"../lib/common.nz\";\nfn main() -> Int { shared(2) }\n",
    ),
    ("lib/common.nz", "pub fn shared(n: Int) -> Int { n }\n"),
];

#[test]
fn a_module_two_entry_points_import_is_compiled_once() {
    // N5 proved the two compilations generate identical code for the shared module. This
    // is that turned into reuse: the second executable does not compile it again.
    let dir = tempfile::tempdir().expect("tempdir");
    project(dir.path(), TWO_ROOTS);

    let first = build(dir.path(), "app.nz");
    assert_eq!(first.compiled, first.units);

    let (ok, second) = build_in(dir.path(), "tool/run.nz", "tool-prog", &[]);
    assert!(ok.ok, "{}", ok.stderr);
    let second = second.expect("a report");
    assert!(
        second.reused >= 1,
        "the shared module was compiled again: {second:?}"
    );

    // And the decisive evidence, independent of any counter: the unit is the same bytes.
    let from_app = unit_of(&emitted(dir.path(), "app.nz", "x"), "lib/common.nz");
    let from_tool = unit_of(&emitted(dir.path(), "tool/run.nz", "y"), "lib/common.nz");
    assert_eq!(from_app, from_tool);
}

#[test]
fn a_different_root_gets_a_different_entry_object() {
    // The entry wrapper names the root module's `main`, so two roots are two entry units
    // and neither may be handed the other's object. No mechanism beyond the generic key
    // is involved: the IR differs, so the key differs.
    let dir = tempfile::tempdir().expect("tempdir");
    project(dir.path(), TWO_ROOTS);
    let app = emitted(dir.path(), "app.nz", "x");
    let tool = emitted(dir.path(), "tool/run.nz", "y");
    let entry = |units: &[(String, String)]| {
        units
            .iter()
            .find(|(_, ir)| ir.contains("define i32 @main("))
            .map(|(_, ir)| ir.clone())
            .expect("an entry unit")
    };
    assert_ne!(entry(&app), entry(&tool));
}

// ---------------------------------------------------------------------------
// §35, §36, §37: graph shapes
// ---------------------------------------------------------------------------

#[test]
fn three_modules_with_one_private_name_keep_three_objects() {
    let dir = tempfile::tempdir().expect("tempdir");
    project(
        dir.path(),
        &[
            (
                "main.nz",
                "use \"a.nz\";\nuse \"b.nz\";\nuse \"c.nz\";\nfn main() -> Int { ea() + eb() + ec() }\n",
            ),
            (
                "a.nz",
                "fn helper() -> Int { 1 }\npub fn ea() -> Int { helper() }\n",
            ),
            (
                "b.nz",
                "fn helper() -> Int { 2 }\npub fn eb() -> Int { helper() }\n",
            ),
            (
                "c.nz",
                "fn helper() -> Int { 3 }\npub fn ec() -> Int { helper() }\n",
            ),
        ],
    );
    let cold = build(dir.path(), "main.nz");
    // The small-block heap's unit too (R1.5 3.1).
    assert_eq!(
        cold.units,
        7 + crate::common::PLATFORM_UNITS,
        "four modules, a runtime, the small-block heap and an entry"
    );
    assert_eq!(
        cold.stored,
        7 + crate::common::PLATFORM_UNITS,
        "two units shared an object"
    );

    let warm = build(dir.path(), "main.nz");
    assert_eq!(warm.reused, 7 + crate::common::PLATFORM_UNITS);
    // Each unit found its own object, so the program still computes what it should —
    // `1 + 2 + 3`, with each `helper` the one its own module defines.
    assert_eq!(run(dir.path(), "prog").stdout, "6");
}

#[test]
fn a_diamond_compiles_its_base_once() {
    let dir = tempfile::tempdir().expect("tempdir");
    project(
        dir.path(),
        &[
            (
                "a.nz",
                "use \"b.nz\";\nuse \"c.nz\";\nfn main() -> Int { fb() + fc() }\n",
            ),
            ("b.nz", "use \"d.nz\";\npub fn fb() -> Int { fd() }\n"),
            ("c.nz", "use \"d.nz\";\npub fn fc() -> Int { fd() }\n"),
            ("d.nz", "pub fn fd() -> Int { 2 }\n"),
        ],
    );
    let cold = build(dir.path(), "a.nz");
    // Four modules, the runtime, the small-block heap (R1.5 3.1) and the entry.
    assert_eq!(
        cold.units,
        7 + crate::common::PLATFORM_UNITS,
        "d.nz was counted once per import edge"
    );
    assert_eq!(cold.compiled, 7 + crate::common::PLATFORM_UNITS);
    assert_eq!(
        build(dir.path(), "a.nz").reused,
        7 + crate::common::PLATFORM_UNITS
    );
}

#[test]
fn a_legal_import_cycle_caches_and_relinks() {
    // Object reuse imposes no ordering, because a linker has no opinion about which
    // object was produced first.
    let dir = tempfile::tempdir().expect("tempdir");
    project(
        dir.path(),
        &[
            (
                "a.nz",
                "use \"b.nz\";\npub fn ping() -> Int { 1 }\nfn main() -> Int { pong() }\n",
            ),
            ("b.nz", "use \"a.nz\";\npub fn pong() -> Int { ping() }\n"),
        ],
    );
    let cold = build(dir.path(), "a.nz");
    assert_eq!(cold.compiled, cold.units);
    assert_eq!(build(dir.path(), "a.nz").reused, cold.units);
}

// ---------------------------------------------------------------------------
// §16, §38: what a warm store may never bypass
// ---------------------------------------------------------------------------

#[test]
fn a_module_an_edit_puts_into_a_call_cycle_is_compiled_again_with_its_stack_check() {
    // Until N49 the subject here was that a warm store could not bypass the recursion
    // refusal. Since N49 recursion compiles, and the property that replaces it is this: an
    // edit to one module can put another module's unchanged function into a call cycle, and
    // that function then needs a stack check its cached object does not have. The key is a
    // digest of the emitted text, which now carries the check, so the old object is not
    // reused — the unchanged module is compiled again.
    let dir = tempfile::tempdir().expect("tempdir");
    project(
        dir.path(),
        &[
            (
                "a.nz",
                "use \"b.nz\";\npub fn ping(n: Int) -> Int { n }\nfn main() -> Int { pong(3) }\n",
            ),
            (
                "b.nz",
                "use \"a.nz\";\npub fn pong(n: Int) -> Int { ping(n) }\n",
            ),
        ],
    );
    build(dir.path(), "a.nz");
    assert_eq!(build(dir.path(), "a.nz").compiled, 0, "not warm");

    // Now `a::ping → b::pong → a::ping`, introduced by editing `a.nz` alone.
    write(
        dir.path(),
        "a.nz",
        "use \"b.nz\";\npub fn ping(n: Int) -> Int { if n == 0 { 0 } else { pong(n - 1) + 1 } }\n\
         fn main() -> Int { pong(3) }\n",
    );
    let (produced, did) = build_in(dir.path(), "a.nz", "prog", &[]);
    assert!(produced.ok, "{}", produced.stderr);
    let did = did.expect("a summary");
    assert!(
        did.compiled >= 2,
        "b.nz's object would be reused without the stack check its function now needs: {did:?}"
    );
    let ran = Command::new(dir.path().join(crate::common::exe_name("prog")))
        .output()
        .expect("run");
    assert_eq!(String::from_utf8_lossy(&ran.stdout).trim(), "3");
}

// ---------------------------------------------------------------------------
// §32, §46, §47: a reused object means the same program
// ---------------------------------------------------------------------------

const FAILING: &[(&str, &str)] = &[
    (
        "app.nz",
        "use \"lib/util.nz\";\nfn main() -> Int { boom(1) }\n",
    ),
    (
        "tool/run.nz",
        "use \"../lib/util.nz\";\nfn main() -> Int { boom(2) }\n",
    ),
    (
        "lib/util.nz",
        "fn zero() -> Int { 0 }\npub fn boom(n: Int) -> Int { n / zero() }\n",
    ),
];

#[test]
fn a_runtime_failure_from_a_reused_object_still_names_its_own_module() {
    // N5 fixed a real defect here — every failure used to name the file `nazm build` was
    // invoked on — and a cache is exactly the mechanism that could bring it back, by
    // handing one executable's object to another.
    let dir = tempfile::tempdir().expect("tempdir");
    project(dir.path(), FAILING);

    let (ok, _) = build_in(dir.path(), "app.nz", "app", &[]);
    assert!(ok.ok, "{}", ok.stderr);
    let first = run(dir.path(), "app");

    let (ok, did) = build_in(dir.path(), "tool/run.nz", "tool-run", &[]);
    assert!(ok.ok, "{}", ok.stderr);
    assert!(
        did.expect("a report").reused >= 1,
        "the failing module was not reused, so this proves nothing"
    );
    let second = run(dir.path(), "tool-run");

    assert_eq!(
        first.stderr,
        "nazm: error[N0401]: division by zero at lib/util.nz:2:32"
    );
    assert_eq!(second.stderr, first.stderr);
}

#[test]
fn cold_warm_and_disabled_builds_produce_the_same_program() {
    let dir = tempfile::tempdir().expect("tempdir");
    project(dir.path(), A_CALLS_B);

    let (cold, _) = build_in(dir.path(), "a.nz", "cold", &["--no-cache"]);
    assert!(cold.ok, "{}", cold.stderr);
    let disabled = run(dir.path(), "cold");

    build(dir.path(), "a.nz");
    let first = run(dir.path(), "prog");
    let warm = build(dir.path(), "a.nz");
    assert_eq!(warm.compiled, 0);
    let second = run(dir.path(), "prog");

    assert_eq!(disabled, first);
    assert_eq!(first, second);
}

#[test]
fn deleting_the_whole_store_changes_nothing() {
    // No build correctness may point into derived data. Deleting it costs time and
    // nothing else, which is what makes it a cache.
    let dir = tempfile::tempdir().expect("tempdir");
    project(dir.path(), A_CALLS_B);
    build(dir.path(), "a.nz");
    let before = run(dir.path(), "prog");

    std::fs::remove_dir_all(dir.path().join(".nazm")).expect("delete the store");
    let again = build(dir.path(), "a.nz");
    assert_eq!(
        again.compiled, again.units,
        "something survived the deletion"
    );
    assert_eq!(run(dir.path(), "prog"), before);
}

#[test]
fn a_damaged_object_is_recompiled_rather_than_linked() {
    // The end-to-end form of the store's own tests: a wrong byte in a cached object must
    // become a miss, not a linker failure and not a program.
    let dir = tempfile::tempdir().expect("tempdir");
    project(dir.path(), A_CALLS_B);
    let cold = build(dir.path(), "a.nz");
    let before = run(dir.path(), "prog");

    let mut damaged = 0;
    let mut stack = vec![dir.path().join(".nazm").join("native")];
    while let Some(d) = stack.pop() {
        for entry in std::fs::read_dir(&d).expect("read").flatten() {
            let path = entry.path();
            if path.is_dir() {
                stack.push(path);
            } else {
                let mut raw = std::fs::read(&path).expect("read");
                let last = raw.len() - 1;
                raw[last] ^= 0xff;
                std::fs::write(&path, raw).expect("damage");
                damaged += 1;
            }
        }
    }
    assert_eq!(
        Ok(damaged),
        usize::try_from(cold.units),
        "nothing was damaged"
    );

    let after = build(dir.path(), "a.nz");
    assert_eq!(after.rejected, after.units, "a damaged object was believed");
    assert_eq!(after.compiled, after.units);
    assert_eq!(run(dir.path(), "prog"), before);
}

// ---------------------------------------------------------------------------
// §39, §40, §57: the support artefacts
// ---------------------------------------------------------------------------

#[test]
fn two_programs_needing_the_same_support_share_one_runtime_object() {
    // The runtime unit's content is a whole-program fact, but a small one: which helper
    // sets the program reached. Two programs that reached the same sets emit the same
    // bytes and therefore share an object, with no rule about runtimes anywhere.
    let dir = tempfile::tempdir().expect("tempdir");
    project(
        dir.path(),
        &[
            ("one.nz", "fn main() -> Int { 1 }\n"),
            ("two.nz", "fn main() -> Int { 2 }\n"),
        ],
    );
    let first = build(dir.path(), "one.nz");
    assert_eq!(first.compiled, first.units);

    let (ok, second) = build_in(dir.path(), "two.nz", "prog2", &[]);
    assert!(ok.ok, "{}", ok.stderr);
    let second = second.expect("a report");
    // The small-block heap's unit (R1.5 3.1) is the same text in both, so it is shared too.
    assert_eq!(
        second.reused,
        2 + crate::common::PLATFORM_UNITS,
        "exactly the runtime and the small-block heap should be shared: {second:?}"
    );
}

#[test]
fn every_unit_declares_the_runtime_it_calls_as_the_registry_states_it() {
    // A caller compiled against an old runtime ABI is unsafe even when the runtime object itself
    // is rebuilt. Until N105 every unit declared every helper so that a signature's change
    // reached every unit's bytes. Since N105 a unit declares exactly the entries its LIR calls,
    // each with the signature the registry states — so a changed signature changes the text of
    // every unit that calls the entry — and every object key also covers the runtime's
    // revision and digest (`the_runtime_s_digest_is_part_of_every_configuration`).
    let dir = tempfile::tempdir().expect("tempdir");
    project(dir.path(), A_CALLS_B);
    let units = emitted(dir.path(), "a.nz", "prog");
    let a = unit_of(&units, "a.nz");
    let declared: Vec<&str> = a
        .lines()
        .filter(|l| {
            l.starts_with("declare")
                && l.contains("@nz.")
                && !l.contains("@nz.m.")
                && !l.contains("@nz.u.")
                && !l.contains("@llvm.")
        })
        .collect();
    assert!(
        declared.iter().any(|d| d.contains("@nz.fail(ptr, i64)")),
        "{declared:?}"
    );
    let word = |w: &nazm_lir::runtime::Word| match w {
        nazm_lir::runtime::Word::I64 => "i64",
        nazm_lir::runtime::Word::I32 => "i32",
        nazm_lir::runtime::Word::Ptr => "ptr",
        nazm_lir::runtime::Word::Bit => "i1",
        nazm_lir::runtime::Word::F32 => "float",
        nazm_lir::runtime::Word::F64 => "double",
    };
    for d in &declared {
        let name = d
            .split('@')
            .nth(1)
            .and_then(|r| r.split('(').next())
            .unwrap_or_default();
        let entry = nazm_lir::runtime::import(name)
            .unwrap_or_else(|| panic!("`{name}` is declared and not in the registry"));
        let params = entry.params.iter().map(word).collect::<Vec<_>>().join(", ");
        let ret = entry.ret.as_ref().map_or("void", word);
        assert_eq!(*d, format!("declare {ret} @{name}({params})"), "{name}");
    }
}

// ---------------------------------------------------------------------------
// §41: the two caches are independent in both directions
// ---------------------------------------------------------------------------

#[test]
fn a_semantic_hit_does_not_imply_a_native_hit() {
    // A warm semantic store says the program still means what it meant. It says nothing
    // about a target or an optimisation level, and it must not be allowed to.
    let dir = tempfile::tempdir().expect("tempdir");
    project(dir.path(), A_CALLS_B);

    let check = |extra: &[&str]| {
        let out = Command::new(NAZM)
            .args(["check", "a.nz", "--cache-report"])
            .args(extra)
            .current_dir(dir.path())
            .output()
            .expect("check");
        assert!(
            out.status.success(),
            "{}",
            String::from_utf8_lossy(&out.stderr)
        );
        let text = String::from_utf8_lossy(&out.stdout);
        let line = text
            .lines()
            .find(|l| l.contains("nazm.check-report/1"))
            .expect("a report")
            .to_owned();
        serde_json::from_str::<Value>(&line).expect("a report")["reused"]
            .as_u64()
            .unwrap_or(u64::MAX)
    };

    assert_eq!(check(&[]), 0, "cold");
    // Two project modules and the core prelude.
    assert_eq!(check(&[]), 3, "the semantic store is warm");

    // Warm semantically, and entirely cold natively, because no object for this
    // configuration has ever been produced.
    let (ok, did) = build_in(dir.path(), "a.nz", "prog2", &["--opt-level", "2"]);
    assert!(ok.ok, "{}", ok.stderr);
    let did = did.expect("a report");
    assert_eq!(did.reused, 0);
    assert_eq!(did.compiled, did.units);

    // And the reverse, which the comment tests above establish from the other side: the
    // semantic store is still warm after a build that reused every object.
    assert_eq!(build(dir.path(), "a.nz").compiled, did.units);
    assert_eq!(build(dir.path(), "a.nz").compiled, 0);
    assert_eq!(check(&[]), 3);
}

// --- records, and the boundary they must not blur ---------------------------------------

/// A calls B, and B exports a record.
const A_USES_B_RECORD: &[(&str, &str)] = &[
    (
        "a.nz",
        "use \"b.nz\";\n\
         fn main(out: OutCap) -> Int { let p = at(21); print(int_to_str(p.x + p.x)); 0 }\n",
    ),
    (
        "b.nz",
        "pub struct Point {\n    x: Int,\n}\n\
         struct Hidden {\n    n: Int,\n}\n\
         fn secret() -> Int { Hidden(n: 0).n }\n\
         pub fn at(n: Int) -> Point { Point(x: n + secret()) }\n",
    ),
];

#[test]
fn a_record_program_is_compiled_cold_and_reused_warm() {
    let dir = tempfile::tempdir().expect("tempdir");
    project(dir.path(), A_USES_B_RECORD);
    let first = build(dir.path(), "a.nz");
    assert_eq!(first.reused, 0);
    assert_eq!(run(dir.path(), "prog").stdout, "420");

    let second = build(dir.path(), "a.nz");
    assert_eq!(second.compiled, 0, "nothing changed, so nothing to compile");
    assert_eq!(second.reused, second.units);
}

#[test]
fn a_private_record_added_to_a_dependency_leaves_the_caller_s_object_reusable() {
    // N6's boundary, asked of records: A's unit names B through a `declare` and a `call`,
    // and a record B keeps to itself is not in A's text — so it cannot move A's key.
    // Nothing about `ObjectKey` had to learn what a record is for this to hold.
    let dir = tempfile::tempdir().expect("tempdir");
    project(dir.path(), A_USES_B_RECORD);
    build(dir.path(), "a.nz");

    write(
        dir.path(),
        "b.nz",
        "pub struct Point {\n    x: Int,\n}\n\
         struct Hidden {\n    n: Int,\n    extra: Str,\n}\n\
         struct Another {\n    m: Int,\n}\n\
         fn secret() -> Int { str_len(Hidden(n: 0, extra: \"\").extra) + Another(m: 0).m }\n\
         pub fn at(n: Int) -> Point { Point(x: n + secret()) }\n",
    );
    let after = build(dir.path(), "a.nz");
    assert_eq!(
        after.compiled, 1,
        "only b.nz's unit should have been compiled"
    );
    assert_eq!(after.reused, after.units - 1);
    assert_eq!(run(dir.path(), "prog").stdout, "420");
}

#[test]
fn a_record_a_unit_never_mentions_is_not_in_its_text() {
    // The other half of the same boundary, read out of the IR rather than inferred from a cache
    // hit: a unit's text depends on the record types **it uses**, closed over field types, and
    // on nothing else. A record declared in another module and never used here would otherwise
    // put that module's edits into this module's key. Since N105 a record is bytes at offsets,
    // so the boundary is stated as what it protects: the other module's record changes, and
    // this unit's text does not.
    let dir = tempfile::tempdir().expect("tempdir");
    let b = |field: &str| {
        format!("pub struct Unused {{\n    x: Int,{field}\n}}\npub fn plain() -> Int {{ Unused(x: 1{}).x }}\n",
            if field.is_empty() { "" } else { ", y: 2" })
    };
    project(
        dir.path(),
        &[
            ("a.nz", "use \"b.nz\";\nfn main() -> Int { plain() }\n"),
            ("b.nz", &b("")),
        ],
    );
    let before = emitted(dir.path(), "a.nz", "prog");
    write(dir.path(), "b.nz", &b("\n    y: Int,"));
    let after = emitted(dir.path(), "a.nz", "prog");
    assert_eq!(
        unit_of(&before, "a.nz"),
        unit_of(&after, "a.nz"),
        "a.nz never uses `Unused`, and its text moved when `Unused` did"
    );
    assert_ne!(unit_of(&before, "b.nz"), unit_of(&after, "b.nz"));
}

#[test]
fn a_record_type_is_named_from_its_durable_identity_and_not_its_position() {
    // Two modules each declare a private `Thing`, each owning a string. Each unit generates
    // helpers for its own, and their names must differ — a name derived from a declaration
    // index or a load order would have made them one function to anything that merged them,
    // which is the miscompile N5 removed for functions. Since N105 the helpers are what a
    // record's name names: its layout is bytes.
    let dir = tempfile::tempdir().expect("tempdir");
    project(
        dir.path(),
        &[
            (
                "main.nz",
                "use \"a.nz\";\nuse \"b.nz\";\nfn main() -> Int { from_a() + from_b() }\n",
            ),
            (
                "a.nz",
                "struct Thing {\n    n: Str,\n}\npub fn from_a() -> Int { let t = Thing(n: int_to_str(1)); let u = t; str_len(u.n) }\n",
            ),
            (
                "b.nz",
                "struct Thing {\n    m: Str,\n}\npub fn from_b() -> Int { let t = Thing(m: int_to_str(22)); let u = t; str_len(u.m) }\n",
            ),
        ],
    );
    let units = emitted(dir.path(), "main.nz", "prog");
    let a = unit_of(&units, "a.nz");
    let b = unit_of(&units, "b.nz");
    let names_in = |text: &str| -> Vec<String> {
        text.lines()
            .filter(|l| l.starts_with("define internal void @nz.h."))
            .filter_map(|l| l.split('@').nth(1).and_then(|r| r.split('(').next()))
            .map(ToOwned::to_owned)
            .collect()
    };
    let (an, bn) = (names_in(&a), names_in(&b));
    assert!(!an.is_empty() && !bn.is_empty(), "{a}\n{b}");
    for x in &an {
        assert!(!bn.contains(x), "two modules' `Thing` share a helper: {x}");
    }
    assert!(an.iter().all(|n| n.contains("a_2Enz")), "{an:?}");
    assert!(bn.iter().all(|n| n.contains("b_2Enz")), "{bn:?}");
}

#[test]
fn reordering_a_records_fields_changes_no_object() {
    // `docs/user/spec.md` says field order is not semantic; the layout is canonical by field
    // name, so the claim holds of the object file too. A source edit that means nothing
    // must not produce a different binary, or the compiler and the linker would disagree
    // about whether anything happened.
    let dir = tempfile::tempdir().expect("tempdir");
    project(
        dir.path(),
        &[(
            "m.nz",
            "struct Point {\n    x: Int,\n    label: Str,\n}\n\
             fn main() -> Int { let p = Point(x: 1, label: \"ab\"); p.x + str_len(p.label) }\n",
        )],
    );
    let before = emitted(dir.path(), "m.nz", "prog");
    write(
        dir.path(),
        "m.nz",
        "struct Point {\n    label: Str,\n    x: Int,\n}\n\
         fn main() -> Int { let p = Point(x: 1, label: \"ab\"); p.x + str_len(p.label) }\n",
    );
    let after = emitted(dir.path(), "m.nz", "prog");
    assert_eq!(
        unit_of(&before, "m.nz"),
        unit_of(&after, "m.nz"),
        "reordering two field declarations changed the emitted IR"
    );
}

// --- enums, and the boundary they must not blur ------------------------------------------

/// A calls B, and B exports an enum A matches on.
const A_USES_B_ENUM: &[(&str, &str)] = &[
    (
        "a.nz",
        "use \"b.nz\";\n\
         fn main(out: OutCap) -> Int { let s = start(21); \
         print(int_to_str(match s { State.Ready() => 0, State.Done(code: c) => c * 20, })); 0 }\n",
    ),
    (
        "b.nz",
        "pub enum State {\n    Ready,\n    Done(code: Int),\n}\n\
         enum Hidden {\n    A,\n}\n\
         fn secret() -> Int { match Hidden.A() { Hidden.A() => 0, } }\n\
         pub fn start(n: Int) -> State { State.Done(code: n + secret()) }\n",
    ),
];

#[test]
fn an_enum_program_is_compiled_cold_and_reused_warm() {
    let dir = tempfile::tempdir().expect("tempdir");
    project(dir.path(), A_USES_B_ENUM);
    let first = build(dir.path(), "a.nz");
    assert_eq!(first.reused, 0);
    assert_eq!(run(dir.path(), "prog").stdout, "4200");

    let second = build(dir.path(), "a.nz");
    assert_eq!(second.compiled, 0, "nothing changed, so nothing to compile");
    assert_eq!(second.reused, second.units);
}

#[test]
fn a_private_enum_added_to_a_dependency_leaves_the_caller_s_object_reusable() {
    // §112 and §113. `ObjectKey` is keyed on the text a unit actually produces, and an
    // enum B keeps to itself is not in A's text — so it cannot move A's key. Nothing
    // about `ObjectKey` had to learn what an enum is for this to hold.
    let dir = tempfile::tempdir().expect("tempdir");
    project(dir.path(), A_USES_B_ENUM);
    build(dir.path(), "a.nz");

    write(
        dir.path(),
        "b.nz",
        "pub enum State {\n    Ready,\n    Done(code: Int),\n}\n\
         enum Hidden {\n    A(n: Str),\n    B,\n}\n\
         enum Another {\n    Only,\n}\n\
         fn secret() -> Int { match Hidden.B() { Hidden.A(n: s) => str_len(s), \
         Hidden.B() => 0, } + match Another.Only() { Another.Only() => 0, } }\n\
         pub fn start(n: Int) -> State { State.Done(code: n + secret()) }\n",
    );
    let after = build(dir.path(), "a.nz");
    assert_eq!(
        after.compiled, 1,
        "only b.nz's unit should have been compiled"
    );
    assert_eq!(after.reused, after.units - 1);
    assert_eq!(run(dir.path(), "prog").stdout, "4200");
}

#[test]
fn an_enum_a_unit_never_mentions_is_not_in_its_text() {
    // The other half, read out of the IR: a unit's text depends on the enum types **it uses**,
    // closed over payload types, and nothing else — so an enum it never uses changes, and its
    // text does not (N105: an enum is bytes at offsets).
    let dir = tempfile::tempdir().expect("tempdir");
    let b = |extra: &str| {
        format!(
            "pub enum Unused {{\n    A(x: Int),{extra}\n}}\n\
                 pub fn plain() -> Int {{ match Unused.A(x: 1) {{ Unused.A(x: n) => n,{} }} }}\n",
            if extra.is_empty() {
                ""
            } else {
                " Unused.B(s: s) => str_len(s),"
            }
        )
    };
    project(
        dir.path(),
        &[
            ("a.nz", "use \"b.nz\";\nfn main() -> Int { plain() }\n"),
            ("b.nz", &b("")),
        ],
    );
    let before = emitted(dir.path(), "a.nz", "prog");
    write(dir.path(), "b.nz", &b("\n    B(s: Str),"));
    let after = emitted(dir.path(), "a.nz", "prog");
    assert_eq!(unit_of(&before, "a.nz"), unit_of(&after, "a.nz"));
    assert_ne!(unit_of(&before, "b.nz"), unit_of(&after, "b.nz"));
}

#[test]
fn reordering_an_enums_variants_changes_no_object() {
    // `docs/user/spec.md` says variant order is not semantic, so the discriminant is derived
    // from the names — and the claim holds of the object file too. A source edit that
    // means nothing must not produce a different binary. The same for payload fields.
    for (what, before, after) in [
        (
            "variants",
            "enum E {\n    Ready,\n    Done(code: Int, why: Str),\n}\n",
            "enum E {\n    Done(code: Int, why: Str),\n    Ready,\n}\n",
        ),
        (
            "payload fields",
            "enum E {\n    Ready,\n    Done(code: Int, why: Str),\n}\n",
            "enum E {\n    Ready,\n    Done(why: Str, code: Int),\n}\n",
        ),
    ] {
        const BODY: &str = "fn main() -> Int { match E.Done(code: 1, why: \"ab\") { \
                            E.Ready() => 0, E.Done(code: c, why: w) => c + str_len(w), } }\n";
        let dir = tempfile::tempdir().expect("tempdir");
        project(dir.path(), &[("m.nz", &format!("{before}{BODY}"))]);
        let first = emitted(dir.path(), "m.nz", "prog");
        write(dir.path(), "m.nz", &format!("{after}{BODY}"));
        let second = emitted(dir.path(), "m.nz", "prog");
        assert_eq!(
            unit_of(&first, "m.nz"),
            unit_of(&second, "m.nz"),
            "reordering {what} changed the emitted text"
        );
    }
}

#[test]
fn an_enum_type_is_named_from_its_durable_identity_and_not_its_position() {
    // Two modules each declare a private `Thing`, each owning a string: each unit's helpers for
    // its own are named apart, by module — the same removal N5 made for functions and N9 for
    // records, stated on what a type's name names since N105.
    let dir = tempfile::tempdir().expect("tempdir");
    project(
        dir.path(),
        &[
            (
                "main.nz",
                "use \"a.nz\";\nuse \"b.nz\";\nfn main() -> Int { from_a() + from_b() }\n",
            ),
            (
                "a.nz",
                "enum Thing {\n    N(n: Str),\n}\n\
                 pub fn from_a() -> Int { let t = Thing.N(n: int_to_str(1)); let u = t; match u { Thing.N(n: n) => str_len(n), } }\n",
            ),
            (
                "b.nz",
                "enum Thing {\n    M(m: Str),\n}\n\
                 pub fn from_b() -> Int { let t = Thing.M(m: int_to_str(22)); let u = t; match u { Thing.M(m: m) => str_len(m), } }\n",
            ),
        ],
    );
    let units = emitted(dir.path(), "main.nz", "prog");
    let a = unit_of(&units, "a.nz");
    let b = unit_of(&units, "b.nz");
    let names_in = |text: &str| -> Vec<String> {
        text.lines()
            .filter(|l| l.starts_with("define internal void @nz.h."))
            .filter_map(|l| l.split('@').nth(1).and_then(|r| r.split('(').next()))
            .map(ToOwned::to_owned)
            .collect()
    };
    let (an, bn) = (names_in(&a), names_in(&b));
    assert!(!an.is_empty() && !bn.is_empty(), "{an:?} {bn:?}");
    for x in &an {
        assert!(!bn.contains(x), "two modules' `Thing` share a helper: {x}");
    }
    assert!(an.iter().all(|n| n.contains("a_2Enz")), "{an:?}");
    assert!(bn.iter().all(|n| n.contains("b_2Enz")), "{bn:?}");
}

// --- N11: generic function instances as artefacts of their own ------------------------------
//
// `docs/internal/architecture.md` §7.12. One concrete instance is one unit and one object, named from
// its definition's identity and its type arguments' canonical keys, and never folded into a
// caller's unit. The object cache needs nothing new to reuse one: its key is the instance's
// exact bytes, as every unit's is.

/// What one build did with its generic instances: `(units, compiled, reused)`.
fn instances(dir: &Path, root: &str) -> (u64, u64, u64) {
    let out = Command::new(NAZM)
        .args(["build", root, "-o", "prog", "--build-report"])
        .current_dir(dir)
        .output()
        .expect("build");
    assert!(
        out.status.success(),
        "{}",
        String::from_utf8_lossy(&out.stderr)
    );
    let text = String::from_utf8_lossy(&out.stdout);
    let line = text
        .lines()
        .find(|l| l.contains("nazm.build-report/1"))
        .expect("a report");
    let v: Value = serde_json::from_str(line).expect("json");
    let n = |name: &str| v["native"]["instances"][name].as_u64().unwrap_or(u64::MAX);
    (n("units"), n("compiled"), n("reused"))
}

const GENERIC_B: &str = "pub fn identity[T](x: T) -> T { x }\n\
                         pub fn count[T](xs: Vec[T]) -> Int { vec_len(xs) }\n";

#[test]
fn one_instance_requested_by_two_modules_is_one_unit_and_one_object() {
    let dir = tempfile::tempdir().expect("tempdir");
    project(
        dir.path(),
        &[
            ("b.nz", GENERIC_B),
            (
                "c.nz",
                "use \"b.nz\";\npub fn from_c() -> Int { identity(2) }\n",
            ),
            (
                "a.nz",
                "use \"b.nz\";\nuse \"c.nz\";\nfn main() -> Int { identity(40) + from_c() }\n",
            ),
        ],
    );
    // `identity[Int]` from `a` and from `c`: one instance.
    assert_eq!(instances(dir.path(), "a.nz"), (1, 1, 0));
    assert_eq!(run(dir.path(), "prog").stdout, "42");
    // Warm, it is reused like any unit, and nothing is compiled at all.
    let warm = build(dir.path(), "a.nz");
    assert_eq!(warm.compiled, 0, "{warm:?}");
    assert_eq!(instances(dir.path(), "a.nz"), (1, 0, 1));
    // And it is defined once: exactly one unit carries its body.
    let units = emitted(dir.path(), "a.nz", "prog");
    let defining: Vec<&String> = units
        .iter()
        .filter(|(_, ir)| {
            ir.contains(&format!(
                "define hidden {} @nz.m.b_2Enz.identity.g.Int(",
                crate::common::ret("i64")
            ))
        })
        .map(|(name, _)| name)
        .collect();
    assert_eq!(defining.len(), 1, "{defining:?}");
}

#[test]
fn two_instances_of_one_definition_are_two_symbols_even_where_their_code_coincides() {
    // `identity[Int]` and `identity[Bool]` would be the same machine code on some targets
    // for all a layout could tell. Their identity is their type arguments, not their bytes.
    let dir = tempfile::tempdir().expect("tempdir");
    project(
        dir.path(),
        &[
            ("b.nz", GENERIC_B),
            (
                "a.nz",
                "use \"b.nz\";\nfn main() -> Int { if identity(true) { identity(3) } else { 0 } }\n",
            ),
        ],
    );
    assert_eq!(instances(dir.path(), "a.nz").0, 2);
    let units = emitted(dir.path(), "a.nz", "prog");
    let all: String = units.iter().map(|(_, ir)| ir.as_str()).collect();
    assert!(all.contains("@nz.m.b_2Enz.identity.g.Int("), "{all}");
    assert!(all.contains("@nz.m.b_2Enz.identity.g.Bool("), "{all}");
}

#[test]
fn a_callers_unit_never_carries_a_generic_body() {
    // The module that calls `identity[Int]` declares it and does not define it, so its
    // object is a function of its own source and of `b`'s signatures — not of which
    // instances somebody happened to need.
    let dir = tempfile::tempdir().expect("tempdir");
    project(
        dir.path(),
        &[
            ("b.nz", GENERIC_B),
            ("a.nz", "use \"b.nz\";\nfn main() -> Int { identity(1) }\n"),
        ],
    );
    let units = emitted(dir.path(), "a.nz", "prog");
    let caller = unit_of(&units, "a.nz");
    assert!(
        caller.contains(&format!(
            "declare {} @nz.m.b_2Enz.identity.g.Int(i64)",
            crate::common::ret("i64")
        )),
        "{caller}"
    );
    assert!(
        !caller.contains(&format!(
            "define hidden {} @nz.m.b_2Enz.identity",
            crate::common::ret("i64")
        )),
        "{caller}"
    );
    // Nor does the defining module's own unit: a generic definition has no one body as
    // native code, so `b`'s object is the same whoever instantiates what.
    // (An instance's unit names its definition's file too, which is right for its spans;
    // the module's own unit is the `m` artefact.)
    let modules: Vec<(String, String)> = units
        .iter()
        .filter(|(name, _)| name.starts_with("prog.m"))
        .cloned()
        .collect();
    let definer = unit_of(&modules, "b.nz");
    assert!(!definer.contains("identity"), "{definer}");
}

#[test]
fn one_new_instantiation_compiles_the_caller_and_the_new_instance_and_nothing_else() {
    let dir = tempfile::tempdir().expect("tempdir");
    project(
        dir.path(),
        &[
            ("b.nz", GENERIC_B),
            (
                "c.nz",
                "use \"b.nz\";\npub fn from_c() -> Int { identity(2) }\n",
            ),
            (
                "a.nz",
                "use \"b.nz\";\nuse \"c.nz\";\nfn main() -> Int { identity(40) + from_c() }\n",
            ),
        ],
    );
    let cold = build(dir.path(), "a.nz");
    assert_eq!(cold.reused, 0);
    // `a` starts calling `identity[Str]`: `a`'s own unit changes, one new instance unit
    // appears, and `b`, `c`, `identity[Int]` and the entry are byte-identical — reused.
    write(
        dir.path(),
        "a.nz",
        "use \"b.nz\";\nuse \"c.nz\";\n\
         fn main() -> Int { identity(40) + from_c() + str_len(identity(\"\")) }\n",
    );
    let after = build(dir.path(), "a.nz");
    assert_eq!(instances(dir.path(), "a.nz").0, 2);
    // Compiled: `a`, `identity[Str]`, and the runtime — a program that now handles a string
    // reaches the string helpers it did not reach before.
    assert_eq!(after.compiled, 3, "{after:?}");
    assert_eq!(after.units, cold.units + 1, "{after:?}");
}

#[test]
fn a_generic_body_edit_recompiles_its_instances_and_no_caller() {
    // `docs/user/spec.md`: the body is not part of the interface. So the callers' units do not
    // change — they declare the instance by its symbol and signature — and only the units
    // that carry the body do.
    let dir = tempfile::tempdir().expect("tempdir");
    project(
        dir.path(),
        &[
            (
                "b.nz",
                "pub fn identity[T](x: T) -> T { x }\npub fn other() -> Int { 1 }\n",
            ),
            (
                "c.nz",
                "use \"b.nz\";\npub fn from_c() -> Int { str_len(identity(\"cc\")) }\n",
            ),
            (
                "a.nz",
                "use \"b.nz\";\nuse \"c.nz\";\nfn main() -> Int { identity(40) + from_c() + other() }\n",
            ),
        ],
    );
    let cold = build(dir.path(), "a.nz");
    assert_eq!(run(dir.path(), "prog").stdout, "43");
    write(
        dir.path(),
        "b.nz",
        "pub fn identity[T](x: T) -> T { let y = x; y }\npub fn other() -> Int { 1 }\n",
    );
    let after = build(dir.path(), "a.nz");
    assert_eq!(run(dir.path(), "prog").stdout, "43");
    // Two instances recompile — `identity[Int]` and `identity[Str]` — and nothing else.
    // Not even `b`'s own module unit: its source changed, but only inside a generic body,
    // which that unit never carries. `a`, `c`, `b`, the runtime and the entry are reused.
    assert_eq!(after.compiled, 2, "{after:?}");
    assert_eq!(after.reused, cold.units - 2, "{after:?}");
}

#[test]
fn renaming_a_type_parameter_changes_no_object() {
    let dir = tempfile::tempdir().expect("tempdir");
    project(
        dir.path(),
        &[
            ("b.nz", "pub fn pick[A, B](x: A, y: B) -> A { x }\n"),
            (
                "a.nz",
                "use \"b.nz\";\nfn main() -> Int { pick(1, \"s\") }\n",
            ),
        ],
    );
    build(dir.path(), "a.nz");
    write(
        dir.path(),
        "b.nz",
        "pub fn pick[Left, Right](x: Left, y: Right) -> Left { x }\n",
    );
    let after = build(dir.path(), "a.nz");
    assert_eq!(after.compiled, 0, "a rename is not a change: {after:?}");
}

#[test]
fn a_private_function_a_generic_body_calls_is_bindable_from_the_instance() {
    // The instance is an object of its own, and it calls `secret`, which `b` keeps private.
    // So `secret` is hidden rather than internal — decided by `b`'s own generic bodies,
    // never by who instantiates them.
    let dir = tempfile::tempdir().expect("tempdir");
    project(
        dir.path(),
        &[
            (
                "b.nz",
                "fn secret(n: Int) -> Int { n * 2 }\npub fn twice[T](x: T, n: Int) -> Int { secret(n) }\n",
            ),
            ("a.nz", "use \"b.nz\";\nfn main() -> Int { twice(\"x\", 21) }\n"),
        ],
    );
    build(dir.path(), "a.nz");
    assert_eq!(run(dir.path(), "prog").stdout, "42");
}
