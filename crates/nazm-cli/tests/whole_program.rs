//! R1.5 3.4 (design D13): whole-program optimisation (`docs/internal/architecture.md` §7.120).
//!
//! What a whole build shows: an executable the LLVM backend builds at `-O2` on macOS is linked
//! from LLVM bitcode — the program's units, the standard library's and the runtime's, every one
//! filed as bitcode — and prints what the same program built at `-O0`, with Cranelift and with
//! `--debug` prints, none of which is bitcode; reused from the store, it is the same program.

#![allow(
    clippy::unwrap_used,
    clippy::expect_used,
    clippy::panic,
    clippy::indexing_slicing
)]

use crate::differential::nazm;

use std::path::Path;

/// Strings, a map and the standard library's hash: units in three modules and the runtime.
const WORDS: &str = "fn main() -> Int {
    let counts = hashmap_new[Str, Int]();
    let mut i = 0;
    while i < 2000 {
        let key = int_to_str(i % 37);
        counts[key] += i;
        i = i + 1;
    }
    print(f\"{counts.len()} {counts.top(1)[0].1}\\n\");
    0
}
";

/// How many of the object store's entries hold LLVM bitcode, and how many there are.
fn bitcode(dir: &Path) -> (usize, usize) {
    let mut all = 0;
    let mut bc = 0;
    let store = dir.join(".nazm").join("native");
    for shard in std::fs::read_dir(&store).into_iter().flatten().flatten() {
        for entry in std::fs::read_dir(shard.path())
            .into_iter()
            .flatten()
            .flatten()
        {
            let bytes = std::fs::read(entry.path()).unwrap();
            all += 1;
            let has = |m: &[u8]| bytes.windows(4).any(|w| w == m);
            if has(b"BC\xc0\xde") || has(b"\xde\xc0\x17\x0b") {
                bc += 1;
            }
        }
    }
    (bc, all)
}

/// `WORDS` built with `args` in a fresh project: its output and its store's bitcode count.
fn built(args: &[&str]) -> (String, (usize, usize)) {
    let d = tempfile::tempdir().unwrap();
    std::fs::write(d.path().join("prog.nz"), WORDS).unwrap();
    let mut all = vec!["build", "prog.nz", "-o", "prog"];
    all.extend(args);
    let b = nazm(d.path(), &all);
    assert_eq!(b.code, Some(0), "{args:?}: {}", b.stderr);
    let out = std::process::Command::new(d.path().join(crate::common::exe_name("prog")))
        .output()
        .unwrap();
    assert!(out.status.success(), "{args:?}");
    // Built again from the store: the same program.
    let again = nazm(d.path(), &all);
    assert_eq!(again.code, Some(0), "{args:?}: {}", again.stderr);
    let out2 = std::process::Command::new(d.path().join(crate::common::exe_name("prog")))
        .output()
        .unwrap();
    assert_eq!(out.stdout, out2.stdout, "{args:?}");
    (
        String::from_utf8_lossy(&out.stdout).into_owned(),
        bitcode(d.path()),
    )
}

#[test]
fn an_optimised_macos_build_is_linked_from_bitcode_and_prints_what_the_others_print() {
    let (want, (bc, all)) = built(&["--opt-level", "0"]);
    assert_eq!(want, "37 55000\n0\n");
    assert!(all > 0);
    assert_eq!(bc, 0, "-O0 filed bitcode");
    let (got, (bc, all)) = built(&["--opt-level", "2"]);
    assert_eq!(got, want);
    if cfg!(target_os = "macos") {
        assert_eq!(
            bc, all,
            "an -O2 build filed {bc} of {all} objects as bitcode"
        );
    } else {
        assert_eq!(bc, 0, "whole-program optimisation is macOS's alone");
    }
    for args in [
        &["--opt-level", "2", "--backend", "cranelift"][..],
        &["--opt-level", "2", "--debug"][..],
    ] {
        let (got, (bc, _)) = built(args);
        assert_eq!(got, want, "{args:?}");
        assert_eq!(bc, 0, "{args:?} filed bitcode");
    }
}

/// What `clang` was asked to do by `nazm build ARGS` of `WORDS` in a fresh project: every
/// invocation's arguments, one line each, recorded by a stub ahead of the real driver on `PATH`
/// that then runs it. Whether the build itself succeeds is not asked: for a macOS target on
/// another host its link has no Apple linker, but every unit is compiled first.
#[cfg(unix)] // the stub is an `sh` script
fn driver_lines(args: &[&str]) -> Vec<String> {
    use std::os::unix::fs::PermissionsExt as _;
    let real = std::process::Command::new("sh")
        .args(["-c", "command -v clang"])
        .output()
        .unwrap();
    let real = String::from_utf8(real.stdout).unwrap().trim().to_owned();
    assert!(!real.is_empty(), "no clang on PATH");
    let d = tempfile::tempdir().unwrap();
    let bin = d.path().join("bin");
    std::fs::create_dir_all(&bin).unwrap();
    let log = d.path().join("driver.log");
    let stub = bin.join("clang");
    std::fs::write(
        &stub,
        format!(
            "#!/bin/sh\nprintf '%s\\n' \"$*\" >> '{}'\nexec '{real}' \"$@\"\n",
            log.display()
        ),
    )
    .unwrap();
    std::fs::set_permissions(&stub, std::fs::Permissions::from_mode(0o755)).unwrap();
    std::fs::write(d.path().join("prog.nz"), WORDS).unwrap();
    let path = format!(
        "{}:{}",
        bin.display(),
        std::env::var("PATH").unwrap_or_default()
    );
    let mut all = vec!["build", "--no-cache", "prog.nz", "-o", "prog"];
    all.extend(args);
    let _ = std::process::Command::new(crate::differential::NAZM)
        .current_dir(d.path())
        .env("PATH", path)
        .args(&all)
        .output()
        .unwrap();
    std::fs::read_to_string(&log)
        .unwrap_or_default()
        .lines()
        .map(str::to_owned)
        .collect()
}

/// `--debug` is never optimised whole (its `.dSYM` reads the objects), on any host: for
/// `aarch64-apple-darwin` at `-O2` the units are compiled to bitcode (`-flto=thin`) without it and
/// to machine code with it — read from what the build asks `clang` to do, so no macOS program has
/// to be linked or run.
#[test]
#[cfg(unix)] // the stub is an `sh` script
fn a_debug_build_is_compiled_to_machine_code_even_where_it_would_be_optimised_whole() {
    let target = ["--target", "aarch64-apple-darwin", "--opt-level", "2"];
    let compiles = |lines: &[String]| {
        lines
            .iter()
            .filter(|l| l.contains(" -c "))
            .cloned()
            .collect::<Vec<_>>()
    };
    let whole = compiles(&driver_lines(&target));
    assert!(!whole.is_empty(), "the build compiled nothing");
    assert!(
        whole.iter().all(|l| l.contains("-flto=thin")),
        "an -O2 macOS build compiled a unit to machine code: {whole:#?}"
    );
    let mut args = target.to_vec();
    args.push("--debug");
    let debug = compiles(&driver_lines(&args));
    assert!(!debug.is_empty(), "the debug build compiled nothing");
    assert!(
        debug.iter().all(|l| !l.contains("-flto")),
        "a debug build compiled a unit to bitcode: {debug:#?}"
    );
}
