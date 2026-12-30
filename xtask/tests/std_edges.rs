//! The edges of the standard library a user meets (the bug hunt of 2026-12-31): a power that fits, a
//! random range wider than half of `Int`, a JSON character written as two escapes, a file that cannot
//! be read or written. The program and its answers are `toolchain/interp/tests/cases/std_edges.nz` and
//! `.expected`; the interpreter and the compiled program must both give them. Not in `crates/nazm-cli`,
//! which is the frozen seed.
#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

use std::path::{Path, PathBuf};
use std::process::Command;

/// The workspace's `nazm`: beside this test's own directory, built now if this run did not.
fn nazm(root: &Path) -> PathBuf {
    let mut dir = std::env::current_exe().unwrap();
    dir.pop();
    dir.pop();
    let bin = dir.join(format!("nazm{}", std::env::consts::EXE_SUFFIX));
    if !bin.is_file() {
        let built = Command::new(std::env::var_os("CARGO").unwrap_or_else(|| "cargo".into()))
            .args(["build", "--locked", "-p", "nazm-cli", "--target-dir"])
            .arg(dir.parent().unwrap())
            .current_dir(root)
            .status()
            .unwrap();
        assert!(built.success(), "nazm-cli does not build");
    }
    bin
}

#[test]
fn the_edges_of_the_standard_library_are_values_not_stops() {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).parent().unwrap();
    let cases = root.join("toolchain/interp/tests/cases");
    let expected = std::fs::read_to_string(cases.join("std_edges.expected")).unwrap();
    let expected = expected.replace("\r\n", "\n");
    for how in [&["run", "--interpret"][..], &["run"][..]] {
        let cache = tempfile::tempdir().unwrap();
        let ran = Command::new(nazm(root))
            .args(how)
            .arg(cases.join("std_edges.nz"))
            .env("NAZM_CACHE_DIR", cache.path())
            .env_remove("NAZM_RESULT_REPORT")
            .output()
            .unwrap();
        assert_eq!(
            String::from_utf8_lossy(&ran.stdout).replace("\r\n", "\n"),
            expected,
            "{how:?}: {}",
            String::from_utf8_lossy(&ran.stderr)
        );
        assert_eq!(ran.status.code(), Some(0), "{how:?}");
    }
}
