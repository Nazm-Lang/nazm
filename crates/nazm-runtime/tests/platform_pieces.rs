//! Pieces of the runtime that answer to one system, run — not read — on any host with `clang`.
//!
//! A child's directory checked before it is started (R1d), Darwin's processor count (performance
//! leadership) and macOS's certificate verdict through `SecTrust` (C1) are each plain LLVM IR over
//! calls to the system. Their behaviour shows only on the system they answer to, where a Linux run
//! cannot see it: Linux's `posix_spawnp` refuses a file as a child's directory by itself, and
//! neither `sysconf`'s Darwin names nor `Security.framework` exist there. So each piece is cut out
//! of the runtime's real text for its target, compiled for the host, and driven by a C harness that
//! stands in for the system's calls and says what the piece asked and answered. Each case states a
//! situation and the exact outcome (the precedent: `preemption.rs`).
// The harness is compiled with the host's `clang` and links asm labels the way macOS and Linux do; it has no
// Windows form. The contained Linux run (the mutation killers) and macOS CI run it.
#![cfg(unix)]
#![allow(
    clippy::unwrap_used,
    clippy::expect_used,
    clippy::panic,
    clippy::indexing_slicing
)]

use std::collections::BTreeSet;
use std::path::{Path, PathBuf};
use std::process::Command;

use nazm_runtime::switch::SwitchTarget;
use nazm_runtime::Needs;

/// The text of one `define … @name(` through its closing `}` line, from `text`.
fn function(text: &str, name: &str) -> String {
    let head = format!("@{name}(");
    let start = text
        .match_indices("define ")
        .map(|(i, _)| i)
        .find(|&i| text[i..].lines().next().is_some_and(|l| l.contains(&head)))
        .unwrap_or_else(|| panic!("no `define` of {name}"));
    let end = text[start..].find("\n}\n").expect("an unclosed function") + start + 3;
    text[start..end].to_owned()
}

/// The global names `piece` uses and does not define.
fn used(piece: &str) -> BTreeSet<String> {
    let ident = |c: char| c.is_ascii_alphanumeric() || matches!(c, '_' | '.' | '$' | '-');
    let mut names = BTreeSet::new();
    for (i, _) in piece.match_indices('@') {
        let name: String = piece[i + 1..].chars().take_while(|&c| ident(c)).collect();
        if !name.is_empty() {
            names.insert(name);
        }
    }
    for line in piece.lines().filter(|l| l.starts_with("define ")) {
        names.retain(|n| !line.contains(&format!("@{n}(")));
    }
    names
}

/// A `declare` for what `text` defines as `name`: its header with the linkage and the
/// parameters' names left out.
fn declared_from_definition(header: &str, name: &str) -> String {
    let at = header.find(&format!("@{name}(")).unwrap();
    let result: Vec<&str> = header["define ".len()..at]
        .split_whitespace()
        .filter(|w| {
            !matches!(
                *w,
                "hidden" | "internal" | "private" | "dso_local" | "linkonce_odr" | "weak"
            )
        })
        .collect();
    let open = at + name.len() + 2;
    let close = open + header[open..].find(')').unwrap();
    let params: Vec<String> = header[open..close]
        .split(',')
        .map(|p| {
            p.split_whitespace()
                .filter(|w| !w.starts_with('%'))
                .collect::<Vec<_>>()
                .join(" ")
        })
        .filter(|p| !p.is_empty())
        .collect();
    format!(
        "declare {} @{name}({})",
        result.join(" "),
        params.join(", ")
    )
}

/// `pieces` with a declaration, from `text`, of everything they use and do not define: the
/// system's functions and globals as `text` declares them, and the runtime's own functions as
/// declarations of their definitions — which the harness then defines.
fn with_declarations(text: &str, pieces: &[String]) -> String {
    let all = pieces.concat();
    let mut out = String::new();
    for name in used(&all) {
        let call = format!("@{name}(");
        let global = format!("@{name} = ");
        let line = text
            .lines()
            .find(|l| l.starts_with("declare ") && l.contains(&call))
            .map(str::to_owned)
            .or_else(|| {
                text.lines()
                    .find(|l| l.starts_with(&global))
                    .map(str::to_owned)
            })
            .or_else(|| {
                text.lines()
                    .find(|l| l.starts_with("define ") && l.contains(&call))
                    .map(|h| declared_from_definition(h, &name))
            })
            .unwrap_or_else(|| panic!("nothing in the text declares @{name}"));
        out.push_str(&line);
        out.push('\n');
    }
    out.push('\n');
    out.push_str(&all);
    out
}

/// A scratch directory of this test's own.
fn scratch(name: &str) -> PathBuf {
    let d = std::env::temp_dir().join(format!(
        "nazm-platform-pieces-{name}-{}",
        std::process::id()
    ));
    let _ = std::fs::remove_dir_all(&d);
    std::fs::create_dir_all(&d).unwrap();
    d
}

/// Compile `ir` and `harness` (C) for the host, run it, and return what it printed.
fn run(dir: &Path, ir: &str, harness: &str) -> Option<String> {
    if Command::new("clang").arg("--version").output().is_err() {
        assert!(
            std::env::var("NAZM_REQUIRE_HOST_TOOLS").as_deref() != Ok("1"),
            "NAZM_REQUIRE_HOST_TOOLS=1, and there is no clang"
        );
        eprintln!("SKIP: no clang on this machine");
        return None;
    }
    std::fs::write(dir.join("piece.ll"), ir).unwrap();
    std::fs::write(dir.join("harness.c"), harness).unwrap();
    let built = Command::new("clang")
        .current_dir(dir)
        .args(["-O0", "-w", "-o", "t", "piece.ll", "harness.c"])
        .output()
        .unwrap();
    assert!(
        built.status.success(),
        "{}",
        String::from_utf8_lossy(&built.stderr)
    );
    let ran = Command::new(dir.join("t")).output().unwrap();
    assert!(ran.status.success(), "{:?}", ran);
    let _ = std::fs::remove_dir_all(dir);
    Some(String::from_utf8(ran.stdout).unwrap())
}

/// The C names of the runtime's dotted symbols, as each system's assembler spells them.
const SYM: &str = r#"
#ifdef __APPLE__
#define SYM(n) "_" n
#else
#define SYM(n) n
#endif
"#;

#[test]
fn a_child_s_directory_is_asked_about_first_and_only_a_directory_starts_it() {
    let text = nazm_runtime::emit_runtime(Needs {
        files: true,
        net: true,
        ..Needs::default()
    });
    let ir = with_declarations(
        &text,
        &[
            function(&text, "nz.os_spawn_in"),
            function(&text, "nz.os_has_byte"),
        ],
    );
    // `nz_os_stat` writes size, kind (0 a file, 1 a directory, 2 anything else), time and
    // permissions as four words; a kind of -1 here is a path that is not there (ENOENT).
    let harness = format!(
        "{SYM}{}",
        r#"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
int64_t spawn_in(const char *pp, int64_t pn, void *args, const char *dp, int64_t dn, void *env,
                 int64_t flags) __asm__(SYM("nz.os_spawn_in"));
static int64_t kind; static int started, asked; static char program[64];
void *os_envp(void *env, int64_t *status) __asm__(SYM("nz.os_envp"));
void *os_envp(void *env, int64_t *status) { static void *none[1]; return none; }
void os_envp_free(void *e) __asm__(SYM("nz.os_envp_free"));
void os_envp_free(void *e) {}
char *cstr(const char *p, int64_t n) __asm__(SYM("nz.cstr"));
char *cstr(const char *p, int64_t n) { char *c = malloc(n + 1); memcpy(c, p, n); c[n] = 0; return c; }
int64_t os_errno(void) __asm__(SYM("nz.os_errno"));
int64_t os_errno(void) { return -2; }
int32_t nz_os_stat(const char *path, int64_t *out) {
  asked++;
  if (kind < 0) return -1;
  out[0] = 0; out[1] = kind; out[2] = 0; out[3] = 0;
  return 0;
}
char *os_beside(const char *dir, const char *pp, int64_t pn, int64_t *lenp) __asm__(SYM("nz.os_beside"));
char *os_beside(const char *dir, const char *pp, int64_t pn, int64_t *lenp) {
  char *b = malloc(pn + 16); strcpy(b, "/abs/"); memcpy(b + 5, pp, pn); *lenp = pn + 5; return b;
}
int64_t os_start(const char *pp, int64_t pn, void *args, const char *dir, void *envp, int64_t flags)
    __asm__(SYM("nz.os_start"));
int64_t os_start(const char *pp, int64_t pn, void *args, const char *dir, void *envp, int64_t flags) {
  started++; memcpy(program, pp, pn); program[pn] = 0; return 7;
}
static void one(const char *what, const char *prog, const char *dir, int64_t dn, int64_t k) {
  kind = k; started = 0; asked = 0; program[0] = 0;
  int64_t r = spawn_in(prog, (int64_t)strlen(prog), 0, dir, dn, 0, 0);
  printf("%s: %lld started=%d asked=%d program=%s\n", what, (long long)r, started, asked, program);
}
int main(void) {
  one("here", "sh", "", 0, 9);
  one("a directory", "sh", "d", 1, 1);
  one("a directory, the program beside it", "./p", "d", 1, 1);
  one("a file", "sh", "f", 1, 0);
  one("a file, the program beside it", "./p", "f", 1, 0);
  one("something else", "sh", "s", 1, 2);
  one("nothing there", "sh", "n", 1, -1);
  one("a zero byte", "sh", "a\0b", 3, 1);
  return 0;
}
"#
    );
    let Some(out) = run(&scratch("spawn"), &ir, &harness) else {
        return;
    };
    // -20 is `NotADirectory` (ENOTDIR), -2 `NotFound`, -22 `InvalidInput`: a file is never
    // handed to the system as a child's directory, whatever its `posix_spawnp` would make of it.
    assert_eq!(
        out,
        "here: 7 started=1 asked=0 program=sh\n\
         a directory: 7 started=1 asked=1 program=sh\n\
         a directory, the program beside it: 7 started=1 asked=1 program=/abs/./p\n\
         a file: -20 started=0 asked=1 program=\n\
         a file, the program beside it: -20 started=0 asked=1 program=\n\
         something else: -20 started=0 asked=1 program=\n\
         nothing there: -2 started=0 asked=1 program=\n\
         a zero byte: -22 started=0 asked=0 program=\n"
    );
}

#[test]
fn the_pool_asks_each_system_for_its_processors_online_by_that_system_s_name() {
    // `_SC_NPROCESSORS_ONLN`: 58 in Darwin's <unistd.h>, 84 in glibc's and Bionic's.
    for (target, name) in [
        (SwitchTarget::Aarch64Darwin, 58),
        (SwitchTarget::X86_64Darwin, 58),
        (SwitchTarget::Aarch64Linux, 84),
        (SwitchTarget::X86_64Linux, 84),
    ] {
        let text = nazm_runtime::platform::emit_stack(target);
        // The system's `sysconf` is the harness's, under a name of its own.
        let piece = function(&text, "nz.os_cpus").replace("@sysconf(", "@nz_test_sysconf(");
        let ir = format!("declare i64 @nz_test_sysconf(i32)\n\n{piece}");
        let harness = format!(
            "{SYM}{}",
            r#"
#include <stdio.h>
#include <stdint.h>
int64_t os_cpus(void) __asm__(SYM("nz.os_cpus"));
static int32_t asked; static int64_t answer;
int64_t nz_test_sysconf(int32_t name) { asked = name; return answer; }
int main(void) {
  int64_t said[] = { 8, 1, 0, -1 };
  for (int i = 0; i < 4; i++) {
    asked = 0; answer = said[i];
    int64_t n = os_cpus();
    printf("asked %d, told %lld: %lld\n", asked, (long long)said[i], (long long)n);
  }
  return 0;
}
"#
        );
        let Some(out) = run(&scratch(&format!("cpus-{target:?}")), &ir, &harness) else {
            return;
        };
        assert_eq!(
            out,
            format!(
                "asked {name}, told 8: 8\nasked {name}, told 1: 1\n\
                 asked {name}, told 0: 0\nasked {name}, told -1: 0\n"
            ),
            "{target:?}"
        );
    }
}

#[test]
fn sectrust_s_verdict_is_the_session_s_and_a_certificate_out_of_its_dates_is_said_so() {
    for target in [SwitchTarget::Aarch64Darwin, SwitchTarget::X86_64Darwin] {
        let text = nazm_runtime::tls::emit_tls(target).unwrap();
        let ir = with_declarations(&text, &[function(&text, "nz_tls_verify")]);
        // The session record `SSL_get_ex_data` answers: the anchors at 8, the failure kind at
        // 16, the host at 24 and its length at 32, the framework's sentence from 56.
        let harness = r#"
#include <stdio.h>
#include <stdint.h>
#include <stdbool.h>
#include <string.h>
static char session[512];
static int chain, certs, made, trusted, said, anchored_only;
static int64_t code;
char kCFTypeArrayCallBacks;
int SSL_get_ex_data_X509_STORE_CTX_idx(void) { return 0; }
void *X509_STORE_CTX_get_ex_data(void *xs, int i) { return (void *)1; }
void *SSL_get_ex_data(void *ssl, int i) { return session; }
void *X509_STORE_CTX_get0_untrusted(void *xs) { return chain ? (void *)2 : 0; }
int OPENSSL_sk_num(void *c) { return certs; }
void *OPENSSL_sk_value(void *c, int i) { return (void *)3; }
void *nz_tls_sec(void *x) { return (void *)4; }
void *CFArrayCreateMutable(void *a, int64_t n, void *cb) { return (void *)5; }
void CFArrayAppendValue(void *a, void *v) {}
void CFRelease(void *p) {}
void *CFStringCreateWithBytes(void *a, const void *b, int64_t n, uint32_t e, unsigned char x) {
  return (void *)6;
}
void *SecPolicyCreateSSL(unsigned char server, void *host) { return (void *)7; }
int SecTrustCreateWithCertificates(void *c, void *p, void **t) {
  if (!made) return -50;
  *t = (void *)8; return 0;
}
int SecTrustSetAnchorCertificates(void *t, void *a) { return 0; }
int SecTrustSetAnchorCertificatesOnly(void *t, unsigned char only) { anchored_only = only; return 0; }
int SecTrustSetNetworkFetchAllowed(void *t, unsigned char allowed) { return 0; }
bool SecTrustEvaluateWithError(void *t, void **e) {
  if (trusted) return true;
  if (said) *e = (void *)9;
  return false;
}
int64_t CFErrorGetCode(void *e) { return code; }
void *CFErrorCopyDescription(void *e) { return (void *)10; }
unsigned char CFStringGetCString(void *s, char *buf, int64_t n, uint32_t e) {
  strcpy(buf, "because"); return 1;
}
int nz_tls_verify(void *xs, void *arg);
static void one(const char *what, int c, int n, int m, int t, int s, int64_t k, void *anchors) {
  memset(session, 0, sizeof session);
  *(void **)(session + 8) = anchors;
  *(const char **)(session + 24) = "example.org";
  *(int64_t *)(session + 32) = 11;
  chain = c; certs = n; made = m; trusted = t; said = s; code = k; anchored_only = 0;
  int v = nz_tls_verify(0, 0);
  printf("%s: verdict=%d kind=%lld only=%d text=%s\n", what, v,
         (long long)*(int64_t *)(session + 16), anchored_only, session + 56);
}
int main(void) {
  one("trusted", 1, 2, 1, 1, 0, 0, 0);
  one("trusted by the configuration's anchors", 1, 1, 1, 1, 0, 0, (void *)11);
  one("expired", 1, 2, 1, 0, 1, -67818, 0);
  one("not yet valid", 1, 2, 1, 0, 1, -67819, 0);
  one("another host's", 1, 2, 1, 0, 1, -67602, 0);
  one("untrusted", 1, 2, 1, 0, 1, -67843, 0);
  one("refused without a reason", 1, 2, 1, 0, 0, 0, 0);
  one("no trust object", 1, 2, 0, 1, 0, 0, 0);
  one("an empty chain", 1, 0, 1, 1, 0, 0, 0);
  one("no chain", 0, 0, 1, 1, 0, 0, 0);
  return 0;
}
"#;
        let Some(out) = run(&scratch(&format!("sectrust-{target:?}")), &ir, harness) else {
            return;
        };
        // 0 trusted; -65601 an untrusted chain, -65602 a certificate out of its dates, -65603
        // valid for another name. Only SecTrust's yes is a yes.
        assert_eq!(
            out,
            "trusted: verdict=1 kind=0 only=0 text=\n\
             trusted by the configuration's anchors: verdict=1 kind=0 only=1 text=\n\
             expired: verdict=0 kind=-65602 only=0 text=because\n\
             not yet valid: verdict=0 kind=-65602 only=0 text=because\n\
             another host's: verdict=0 kind=-65603 only=0 text=because\n\
             untrusted: verdict=0 kind=-65601 only=0 text=because\n\
             refused without a reason: verdict=0 kind=-65601 only=0 text=\n\
             no trust object: verdict=0 kind=-65601 only=0 text=\n\
             an empty chain: verdict=0 kind=-65601 only=0 text=\n\
             no chain: verdict=0 kind=-65601 only=0 text=\n",
            "{target:?}"
        );
    }
}
