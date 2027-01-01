//! `@std/http` tries every address of a name; and it keeps a chunked request's body and its unfinished chunk, not the whole stream.
//!
//! The program is `toolchain/interp/tests/cases/http_chunked.nz`, built natively with ten times its
//! chunks and a heap limit of 4 MiB: 2,000 bytes of body in 6 MB on the wire. Before 2026-12-31 the
//! server kept every byte it read, and stopped with `N0406`. It is here and not beside the other HTTP
//! tests because `crates/nazm-cli` is the frozen seed.
#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
#![cfg(unix)]

use std::path::{Path, PathBuf};
use std::process::Command;

/// The workspace's `nazm`: beside this test's own directory, built now if this run did not.
fn nazm(root: &Path) -> PathBuf {
    let mut dir = std::env::current_exe().unwrap();
    dir.pop();
    dir.pop();
    let bin = dir.join("nazm");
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
fn a_chunked_request_costs_the_memory_of_its_body_not_of_its_stream() {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).parent().unwrap();
    let case =
        std::fs::read_to_string(root.join("toolchain/interp/tests/cases/http_chunked.nz")).unwrap();
    let few = "client(net, s, 200, got)";
    assert_eq!(case.matches(few).count(), 1);
    let dir = tempfile::tempdir().unwrap();
    let source = dir.path().join("chunked.nz");
    std::fs::write(&source, case.replace(few, "client(net, s, 2000, got)")).unwrap();
    let exe = dir.path().join("chunked");
    let built = Command::new(nazm(root))
        .args(["build", "--heap-limit", "4194304"])
        .arg(&source)
        .arg("-o")
        .arg(&exe)
        .env("NAZM_CACHE_DIR", dir.path().join("cache"))
        .output()
        .unwrap();
    assert!(
        built.status.success(),
        "{}",
        String::from_utf8_lossy(&built.stderr)
    );
    let ran = Command::new(&exe)
        .env_remove("NAZM_RESULT_REPORT")
        .output()
        .unwrap();
    let shown = String::from_utf8_lossy(&ran.stdout);
    assert_eq!(
        shown.trim_end(),
        format!("1 request\nHTTP/1.1 200 OK\n{}", "0123456789".repeat(20)),
        "{}",
        String::from_utf8_lossy(&ran.stderr)
    );
}

/// `localhost` is `::1` and `127.0.0.1`: a server on either one alone is reached. Before 2027-01-01 the
/// client tried the first address and gave up.
#[test]
fn a_client_tries_every_address_of_a_name() {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).parent().unwrap();
    let dir = tempfile::tempdir().unwrap();
    let source = dir.path().join("get.nz");
    std::fs::write(
        &source,
        "use \"@std/http\"\n\
         fn main(net: NetCap, io: IoCap) -> Int ! { io } {\n\
             match http_connect(net, arg(0), http_client_options()) {\n\
                 Ok(c) => { http_close(c); println(\"connected\") }\n\
                 Err(e) => println(http_error_show(e))\n\
             }\n    0\n}\n",
    )
    .unwrap();
    let exe = dir.path().join("get");
    let built = Command::new(nazm(root))
        .arg("build")
        .arg(&source)
        .arg("-o")
        .arg(&exe)
        .env("NAZM_CACHE_DIR", dir.path().join("cache"))
        .output()
        .unwrap();
    assert!(
        built.status.success(),
        "{}",
        String::from_utf8_lossy(&built.stderr)
    );
    let get = |port: u16| {
        let ran = Command::new(&exe)
            .arg(format!("http://localhost:{port}/"))
            .env_remove("NAZM_RESULT_REPORT")
            .output()
            .unwrap();
        String::from_utf8_lossy(&ran.stdout).trim_end().to_owned()
    };
    let mut free = 0;
    for host in ["127.0.0.1", "::1"] {
        // A machine without IPv6 has no `::1` to listen on.
        let Ok(server) = std::net::TcpListener::bind((host, 0)) else {
            assert_eq!(host, "::1");
            continue;
        };
        free = server.local_addr().unwrap().port();
        assert_eq!(get(free), "connected", "{host}");
    }
    // Nobody on any of them: the error is the connection's.
    assert!(get(free).contains("ConnectionRefused"), "{}", get(free));
}
