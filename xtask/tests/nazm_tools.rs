//! What a user met in the `nazm` that is shipped, which is written in Nazm, and not in the Rust one the
//! other tests run (the bug hunt of 2026-12-31). Built here as the self-builds build it: with a heap limit
//! and the stack `toolchain/selfbuild/stack.sh` names. Not in `crates/nazm-cli`, which is the frozen seed.
#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

use std::fmt::Write as _;
use std::io::Write as _;
use std::path::{Path, PathBuf};
use std::process::{Command, Output, Stdio};

fn root() -> &'static Path {
    Path::new(env!("CARGO_MANIFEST_DIR")).parent().unwrap()
}

/// The workspace's `nazm`: beside this test's own directory, built now if this run did not.
fn seed() -> PathBuf {
    let mut dir = std::env::current_exe().unwrap();
    dir.pop();
    dir.pop();
    let bin = dir.join(format!("nazm{}", std::env::consts::EXE_SUFFIX));
    if !bin.is_file() {
        let built = Command::new(std::env::var_os("CARGO").unwrap_or_else(|| "cargo".into()))
            .args(["build", "--locked", "-p", "nazm-cli", "--target-dir"])
            .arg(dir.parent().unwrap())
            .current_dir(root())
            .status()
            .unwrap();
        assert!(built.success(), "nazm-cli does not build");
    }
    bin
}

/// `nazm` run with `args` and `input`.
fn run(nazm: &Path, args: &[&str], input: &str) -> Output {
    let mut child = Command::new(nazm)
        .args(args)
        .env("NAZM_LIBRARY", root().join("library"))
        .env_remove("NAZM_RESULT_REPORT")
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .unwrap();
    child
        .stdin
        .take()
        .unwrap()
        .write_all(input.as_bytes())
        .unwrap();
    child.wait_with_output().unwrap()
}

/// The program `name` of `programs.txt`, built into `dir` as the self-builds build it.
fn shipped(dir: &Path, name: &str) -> PathBuf {
    let read = |file: &str| {
        std::fs::read_to_string(root().join("toolchain/selfbuild").join(file)).unwrap()
    };
    let (stack, programs) = (read("stack.sh"), read("programs.txt"));
    let stack = stack
        .lines()
        .find_map(|l| l.strip_prefix("TOOL_STACK="))
        .unwrap();
    let source = programs
        .lines()
        .find_map(|l| match l.split_whitespace().collect::<Vec<_>>()[..] {
            [_, n, source] if n == name => Some(source.to_owned()),
            _ => None,
        })
        .unwrap();
    let out = dir.join(format!("shipped-{name}{}", std::env::consts::EXE_SUFFIX));
    let built = Command::new(seed())
        .args(["build", "--heap-limit", "2G", "--stack-size", stack])
        .arg(root().join(source))
        .arg("-o")
        .arg(&out)
        .env("NAZM_LIBRARY", root().join("library"))
        .output()
        .unwrap();
    assert!(
        built.status.success(),
        "{}",
        String::from_utf8_lossy(&built.stderr)
    );
    out
}

/// `(shape, program, what it prints)`, each nested `n` levels.
fn nested(n: usize) -> Vec<(&'static str, String, String)> {
    let mut arms = String::new();
    for i in 0..n {
        write!(
            arms,
            "{}if n == {i} {{ println({i}) }}",
            if i == 0 { "" } else { " else " }
        )
        .unwrap();
    }
    let ones = vec!["1"; n].join(" + ");
    let trues = vec!["true"; n].join(" && ");
    vec![
        (
            "+",
            format!("fn main() {{ println({ones}) }}"),
            n.to_string(),
        ),
        (
            "&&",
            format!("fn main() {{ println({trues}) }}"),
            "true".to_owned(),
        ),
        (
            "()",
            format!(
                "fn main() {{ println({}1{}) }}",
                "(".repeat(n),
                ")".repeat(n)
            ),
            "1".to_owned(),
        ),
        (
            "method",
            format!("fn main() {{ println(\"a\"{}) }}", ".to_upper()".repeat(n)),
            "A".to_owned(),
        ),
        (
            "else if",
            format!("fn main() {{\n let n = {}\n {arms}\n}}", n - 1),
            (n - 1).to_string(),
        ),
    ]
}

#[test]
fn the_shipped_nazm_runs_what_the_language_allows_and_explains_what_it_does_not() {
    let work = tempfile::tempdir().unwrap();
    let nazm = shipped(work.path(), "nazm");
    let file = work.path().join("a.nz");
    let path = file.to_str().unwrap();
    let interpret = |text: &str| {
        std::fs::write(&file, text).unwrap();
        run(&nazm, &["run", "--interpret", path], "")
    };

    // Nested up to the language's 512 levels, a program runs; past them it is refused by name. Some of
    // these ended the compiler itself (`N0408`) at about 70.
    for (shape, text, prints) in nested(480) {
        let ran = interpret(&text);
        let err = String::from_utf8_lossy(&ran.stderr);
        assert_eq!(
            String::from_utf8_lossy(&ran.stdout).trim(),
            prints,
            "{shape}: {err}"
        );
    }
    for (shape, text, _) in nested(600) {
        let ran = interpret(&text);
        let err = String::from_utf8_lossy(&ran.stderr);
        assert!(err.contains("error[N0102]"), "{shape}: {err}");
    }

    // A type written in lower case, as other languages write it, is an error at its place.
    let ran = interpret("fn f(x: int) -> Int { 1 }\nfn main() { println(f(1)) }\n");
    let err = String::from_utf8_lossy(&ran.stderr);
    assert!(
        err.contains("error[N0305]: `int` is not a type") && err.contains("a.nz:1:9"),
        "{err}"
    );

    // `s` is read before the right side assigns it, as in the compiled program.
    let ran = interpret(
        "fn main() {\n let mut s = \"a\"\n s = s + { s = \"b\"\n \"c\" }\n println(s)\n}\n",
    );
    assert_eq!(String::from_utf8_lossy(&ran.stdout).trim(), "ac");

    // A `match` of 2,000 literals nests 4,000 deep on its way between the tools, which once took 80 times
    // its size in indentation and was refused past 2,048.
    let arms: String = (0..2000)
        .map(|i| format!("        {i} => {}\n", i * 7 % 1000))
        .collect();
    let ran = interpret(&format!(
        "fn f(x: Int) -> Int {{\n    match x {{\n{arms}        _ => -1\n    }}\n}}\n\nfn main() {{ println(f(3)) }}\n"
    ));
    assert_eq!(
        String::from_utf8_lossy(&ran.stdout).trim(),
        "21",
        "{}",
        String::from_utf8_lossy(&ran.stderr)
    );

    // A program of two files, named as this host writes a path: `C:\\dir\\main.nz` on Windows, where the
    // tools once looked for the second file in the working directory.
    std::fs::write(work.path().join("other.nz"), "pub fn two() -> Int { 2 }\n").unwrap();
    let ran =
        interpret("use \"other.nz\"\n\nfn main() { println(f\"{two()} {\"a\".to_upper()}\") }\n");
    assert_eq!(
        String::from_utf8_lossy(&ran.stdout).trim(),
        "2 A",
        "{}",
        String::from_utf8_lossy(&ran.stderr)
    );

    // A file this user may not read, or write, is named with the system's reason.
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt as _;
        let allow =
            |mode| std::fs::set_permissions(&file, std::fs::Permissions::from_mode(mode)).unwrap();
        std::fs::write(&file, "fn main() {println(1)}\n").unwrap();
        for (mode, command, says) in [
            (0o000, "check", "cannot read"),
            (0o444, "fmt", "cannot write"),
        ] {
            allow(mode);
            // Root may do both all the same.
            if mode == 0 && std::fs::read(&file).is_ok() {
                break;
            }
            let ran = run(&nazm, &[command, path], "");
            let err = String::from_utf8_lossy(&ran.stderr);
            assert!(
                err.contains(says) && err.contains("Permission denied (os error 13)"),
                "{command}: {err}"
            );
        }
        allow(0o644);
    }

    // Each names a repair that works, in the words the frozen `nazm` uses.
    for (text, says) in [
        (
            "fn main() {\n for i in 0..3 { i += 1 }\n}\n",
            "`let mut next = i`",
        ),
        (
            "fn bump(count: Int) {\n count = 2\n}\nfn main() {}\n",
            "`let mut next = count`",
        ),
        (
            "fn main() {\n let mut t = 0\n let f = || { t += 1 }\n}\n",
            "this closure's body gives no value",
        ),
        (
            "fn main() {\n let rows = [[1]]\n rows[0][0] = 2\n}\n",
            "`let mut item = …[…]`",
        ),
    ] {
        std::fs::write(&file, text).unwrap();
        let said = |nazm: &Path| {
            let ran = run(nazm, &["check", path], "");
            // On Windows the shipped `nazm` writes a path with `/`, the seed as it was given.
            String::from_utf8([ran.stdout, ran.stderr].concat())
                .unwrap()
                .replace('\\', "/")
        };
        let shipped = said(&nazm);
        assert!(shipped.contains(says), "{text}: {shipped}");
        assert!(!shipped.contains("fix:"), "{text}: {shipped}");
        assert_eq!(shipped, said(&seed()), "{text}");
    }
    // A type that is not one is one error, not a second about the value.
    std::fs::write(&file, "fn main() {\n let s: String = \"a\"\n}\n").unwrap();
    let ran = run(&nazm, &["check", path], "");
    let said = String::from_utf8([ran.stdout, ran.stderr].concat()).unwrap();
    assert_eq!(said.matches("error[").count(), 1, "{said}");
    assert!(said.contains("`String` is not a type"), "{said}");

    // A key the map does not hold is reported where `m[key]` is written, not inside the library.
    let ran = interpret(MISSING_KEY);
    let err = String::from_utf8_lossy(&ran.stderr);
    assert!(
        err.contains("this map holds no such key") && err.contains("a.nz:3:11"),
        "{err}"
    );

    // An editor may send the protocol's other header.
    let body = r#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"capabilities":{}}}"#;
    let kind = "Content-Type: application/vscode-jsonrpc; charset=utf-8";
    let ran = run(
        &nazm,
        &["lsp"],
        &format!("Content-Length: {}\r\n{kind}\r\n\r\n{body}", body.len()),
    );
    let (out, err) = (
        String::from_utf8_lossy(&ran.stdout),
        String::from_utf8_lossy(&ran.stderr),
    );
    assert!(out.contains("\"capabilities\""), "{out}{err}");

    // A body that failed is said before the wait it left its scope in, which was all that was said.
    let ran = interpret(HIDDEN_FAILURE);
    let err = String::from_utf8_lossy(&ran.stderr);
    let (index, wait) = (err.find("error[N0405]"), err.find("error[N0417]"));
    assert!(index.is_some() && index < wait, "{err}");
    assert!(err.contains("main waits for its scope's tasks"), "{err}");
    assert_eq!(ran.status.code(), Some(2), "{err}");

    // `nazm test` takes the interpreter's limits, which its own message says to raise.
    std::fs::write(
        &file,
        "fn deep(n: Int) -> Int { if n == 0 { 0 } else { deep(n - 1) + 1 } }\n\n\
         fn main() { println(deep(1000)) }\n",
    )
    .unwrap();
    std::fs::write(work.path().join("a.expected"), "1000\n0\n").unwrap();
    let test = |more: &[&str]| {
        let args = [&["test", "--interpret-only"], more, &[path]].concat();
        let ran = run(&nazm, &args, "");
        let said = String::from_utf8([ran.stdout, ran.stderr].concat()).unwrap();
        (ran.status.code(), said)
    };
    let (code, said) = test(&[]);
    assert!(code != Some(0) && said.contains("error[N0403]"), "{said}");
    let (code, said) = test(&["--max-depth", "5000"]);
    assert_eq!(code, Some(0), "{said}");

    // The session prints a list, and says what to write in place of a `let`.
    let ran = run(
        &nazm,
        &["repl"],
        "[1, 2]\n{ let v = [\"a\"]; v }\nlet v = 3\n1.5\n1 + 1\n",
    );
    let out = String::from_utf8_lossy(&ran.stdout).replace("\r\n", "\n");
    for says in ["= [1, 2]\n", "= [a]\n", "a `let` is not kept", "= 2"] {
        assert!(out.contains(says), "{says}: {out}");
    }

    // A file that begins with a byte-order mark, and a list one item to a line, as the frozen `nazm` has them.
    std::fs::write(
        &file,
        "\u{feff}fn main() {\nlet xs = [\n1, // one\n[2][0],\n]\nprintln(xs.len())\n}\n",
    )
    .unwrap();
    let ran = run(&nazm, &["run", "--interpret", path], "");
    let err = String::from_utf8_lossy(&ran.stderr);
    assert_eq!(String::from_utf8_lossy(&ran.stdout).trim(), "2", "{err}");
    assert_eq!(run(&nazm, &["fmt", path], "").status.code(), Some(0));
    assert_eq!(
        std::fs::read_to_string(&file).unwrap(),
        "fn main() {\n    let xs = [\n        1, // one\n        [2][0],\n    ]\n    println(xs.len())\n}\n"
    );
    assert_eq!(
        run(&seed(), &["fmt", "--check", path], "").status.code(),
        Some(0)
    );

    // The mark is no character of the first line, in a front end's error and in a failed run's place.
    std::fs::write(&file, "\u{feff}fn main() { let xs = [1]; print(xs[7]) }\n").unwrap();
    let ran = run(&nazm, &["run", "--interpret", path], "");
    let err = String::from_utf8_lossy(&ran.stderr);
    assert!(err.contains(":1:35"), "{err}");
    std::fs::write(&file, "\u{feff}fn main() { print(zz) }\n").unwrap();
    let checked = run(&nazm, &["check", path], "");
    let err = String::from_utf8_lossy(&checked.stderr);
    assert!(err.contains(":1:19\n"), "{err}");
    // The frozen `nazm` writes a path on Windows as it is typed, this one with `/`.
    let kept = run(&seed(), &["check", path], "").stderr;
    assert_eq!(
        err.replace('\\', "/"),
        String::from_utf8_lossy(&kept).replace('\\', "/")
    );

    // A comment's space, and a list a `for` goes over.
    std::fs::write(
        &file,
        "fn main() {\nfor x in[1, 2] { print(x) } /* a */ }\n",
    )
    .unwrap();
    assert_eq!(run(&nazm, &["fmt", path], "").status.code(), Some(0));
    assert_eq!(
        std::fs::read_to_string(&file).unwrap(),
        "fn main() {\n    for x in [1, 2] { print(x) } /* a */\n}\n"
    );

    // A package's file under its package's own source root, given: its dependency is found, as without the option.
    for (at, text) in [
        ("geo/nazm.toml", "schema = \"nazm.package/1\"\n\n[package]\nname = \"geo\"\nversion = \"0.1.0\"\n"),
        ("geo/src/lib.nz", "pub fn area(w: Int, h: Int) -> Int { w * h }\n"),
        (
            "app/nazm.toml",
            "schema = \"nazm.package/1\"\n\n[package]\nname = \"app\"\nversion = \"0.1.0\"\nmain = \"main.nz\"\n\n\
             [dependencies]\ngeo = { path = \"../geo\", version = \"0.1.0\" }\n",
        ),
        ("app/src/main.nz", "use \"geo:lib.nz\"\nfn main() { print(area(2, 3)) }\n"),
    ] {
        let to = work.path().join(at);
        std::fs::create_dir_all(to.parent().unwrap()).unwrap();
        std::fs::write(to, text).unwrap();
    }
    let main = work.path().join("app/src/main.nz");
    let main = main.to_str().unwrap();
    let src = work.path().join("app/src");
    let src = src.to_str().unwrap();
    for args in [
        vec!["snapshot", "--json", "--root", main],
        vec!["diagnostics", "--json", "--root", main],
        vec!["core-ir", main],
        vec!["check", "--no-cache", main],
    ] {
        let given = [&args[..], &["--source-root", src]].concat();
        let own = run(&nazm, &given, "");
        let err = String::from_utf8_lossy(&own.stderr);
        assert_eq!(own.status.code(), Some(0), "{given:?}: {err}");
        if cfg!(unix) && !args.contains(&"core-ir") {
            assert_eq!(own.stdout, run(&seed(), &given, "").stdout, "{given:?}");
        }
        assert_eq!(own.stdout, run(&nazm, &args, "").stdout, "{given:?}");
    }

    // The help names no compiler this `nazm` does not have.
    let ran = run(&nazm, &["--help"], "");
    let out = String::from_utf8_lossy(&ran.stdout);
    assert!(
        out.contains("`nazm build`") && !out.contains("Cranelift"),
        "{out}"
    );
}

/// `main` fails inside a scope whose task waits for ever.
const HIDDEN_FAILURE: &str =
    "fn w(c: Chan[Int]) {\n let v: List[Int] = []\n chan_recv_of(c, v)\n}\n\
     fn main(sp: SpawnCap) {\n let c = chan_new_of[Int](1)\n let x = [1]\n \
     scope {\n spawn w(c)\n println(x[5]);\n }\n}\n";

const MISSING_KEY: &str = "fn main() {\n let m: Map[Str, Int] = {}\n println(m[\"zz\"])\n}\n";

/// The three programs together, compiling with Nazm's own code generator. On macOS, where it is the
/// default of `nazm run`.
#[cfg(target_os = "macos")]
#[test]
fn the_shipped_compiler_builds_a_large_function_and_a_run_ends_with_its_reader() {
    use std::io::BufRead as _;

    let work = tempfile::tempdir().unwrap();
    let dir = work.path();
    let built = std::thread::scope(|s| {
        ["nazm", "pl", "cg"]
            .map(|name| s.spawn(move || shipped(dir, name)))
            .map(|t| t.join().unwrap())
    });
    let file = dir.join("a.nz");
    let nazm = |text: &str| {
        std::fs::write(&file, text).unwrap();
        let mut command = Command::new(&built[0]);
        command
            .arg("run")
            .arg(&file)
            .env("NAZM_LIBRARY", root().join("library"))
            .env("NAZM_PIPELINE", &built[1])
            .env("NAZM_NZCG", &built[2])
            .env("NAZM_CACHE_DIR", dir.join("cache"))
            .env_remove("NAZM_RESULT_REPORT")
            .stdin(Stdio::null())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped());
        command
    };

    // One function of more than 1 MiB, whose branches do not reach its end by themselves.
    let items: Vec<String> = (0..20_000).map(|i| i.to_string()).collect();
    let text = format!(
        "fn main() {{\n let xs = [{}]\n println(xs.len() + xs[19999])\n}}\n",
        items.join(", ")
    );
    let ran = nazm(&text).output().unwrap();
    let err = String::from_utf8_lossy(&ran.stderr);
    assert_eq!(
        String::from_utf8_lossy(&ran.stdout).trim(),
        "39999",
        "{err}"
    );

    // A compiled program says where `m[key]` is written too.
    let ran = nazm(MISSING_KEY).output().unwrap();
    let err = String::from_utf8_lossy(&ran.stderr);
    assert!(
        err.contains("this map holds no such key") && err.contains("a.nz:3:11"),
        "{err}"
    );

    // The failure and then the wait, as the interpreter says them.
    let ran = nazm(HIDDEN_FAILURE).output().unwrap();
    let err = String::from_utf8_lossy(&ran.stderr);
    let (index, wait) = (err.find("error[N0405]"), err.find("error[N0417]"));
    assert!(index.is_some() && index < wait, "{err}");
    assert_eq!(ran.status.code(), Some(2), "{err}");

    // An instance that never ends is the program's error, not something this `nazm` lacks.
    let ran = nazm(
        "fn rec[T](x: T, n: Int) -> Int { if n == 0 { 0 } else { rec([x], n - 1) + 1 } }\n\
         fn main() { println(rec(1, 3)) }\n",
    )
    .output()
    .unwrap();
    let err = String::from_utf8_lossy(&ran.stderr);
    assert!(
        err.contains("error[N0357]") && err.contains("a.nz:1:57") && !err.contains("not carried"),
        "{err}"
    );
    assert_eq!(ran.status.code(), Some(1), "{err}");

    // Standard input closed, as a service may start it.
    std::fs::write(&file, "fn main() { println(1) }\n").unwrap();
    let ran = Command::new("/bin/sh")
        .args(["-c", "exec \"$0\" run \"$1\" <&-"])
        .args([&built[0], &file])
        .env("NAZM_LIBRARY", root().join("library"))
        .env("NAZM_PIPELINE", &built[1])
        .env("NAZM_NZCG", &built[2])
        .env("NAZM_CACHE_DIR", dir.join("cache"))
        .env_remove("NAZM_RESULT_REPORT")
        .output()
        .unwrap();
    assert_eq!(
        (ran.status.code(), &ran.stdout[..]),
        (Some(0), &b"1\n"[..]),
        "{}",
        String::from_utf8_lossy(&ran.stderr)
    );

    // Installed, and started by its full path from something that is no shell: it finds its own parts.
    let (bin, parts) = (dir.join("in/bin"), dir.join("in/libexec/nazm"));
    std::fs::create_dir_all(&bin).unwrap();
    std::fs::create_dir_all(&parts).unwrap();
    for (from, to) in [
        (&built[0], bin.join("nazm")),
        (&built[1], parts.join("nazm-pipeline")),
        (&built[2], parts.join("nzcg")),
    ] {
        std::fs::copy(from, to).unwrap();
    }
    let ran = Command::new(bin.join("nazm"))
        .arg("run")
        .arg(&file)
        .env("NAZM_LIBRARY", root().join("library"))
        .env("NAZM_CACHE_DIR", dir.join("cache2"))
        .env("PATH", "/usr/bin:/bin")
        .env_remove("_")
        .env_remove("NAZM_LIBEXEC")
        .env_remove("NAZM_RESULT_REPORT")
        .env_remove("NAZM_PIPELINE")
        .env_remove("NAZM_NZCG")
        .stdin(Stdio::null())
        .output()
        .unwrap();
    assert_eq!(
        (ran.status.code(), &ran.stdout[..]),
        (Some(0), &b"1\n"[..]),
        "{}",
        String::from_utf8_lossy(&ran.stderr)
    );

    // `nazm run FILE | head -1`, of a program that prints for ever.
    let mut child = nazm("fn main() {\n while true { println(\"y\") }\n}\n")
        .spawn()
        .unwrap();
    let mut out = std::io::BufReader::new(child.stdout.take().unwrap());
    let mut first = String::new();
    out.read_line(&mut first).unwrap();
    drop(out);
    assert_eq!(first, "y\n");
    for _ in 0..300 {
        if child.try_wait().unwrap().is_some() {
            return;
        }
        std::thread::sleep(std::time::Duration::from_millis(100));
    }
    child.kill().unwrap();
    panic!("the run did not end when its reader had gone");
}

/// Tasks that only each other could wake are named once while another task runs, and no other waiting task is
/// (`toolchain/commands/tests/stuck-groups`). Each program runs for about 2.5 s, so that the search, once a second,
/// looks while its tasks wait. A `named-` one then has nothing left running and ends with `N0417`; a `quiet-` one's
/// waiting tasks are woken late: by a slow sender, a select or a kill, or through a channel in a message, a struct or
/// another scope.
#[test]
fn a_group_of_tasks_only_each_other_could_wake_is_named() {
    let work = tempfile::tempdir().unwrap();
    let dir = work.path();
    let built = std::thread::scope(|s| {
        ["nazm", "pl", "cg"]
            .map(|name| s.spawn(move || shipped(dir, name)))
            .map(|t| t.join().unwrap())
    });
    let check = |name: &str| {
        let exe = dir.join(format!("{name}{}", std::env::consts::EXE_SUFFIX));
        let out = Command::new(&built[0])
            .arg("build")
            .arg(root().join(format!("toolchain/commands/tests/stuck-groups/{name}.nz")))
            .arg("--out")
            .arg(&exe)
            .env("NAZM_LIBRARY", root().join("library"))
            .env("NAZM_PIPELINE", &built[1])
            .env("NAZM_NZCG", &built[2])
            .output()
            .unwrap();
        let said = String::from_utf8_lossy(&out.stderr);
        assert!(out.status.success(), "{name}: {said}");
        // On macOS once more as a background process, whose timers the system lets run late: the search goes by the
        // clock, not by the naps between its looks.
        let late: &[&str] = if cfg!(target_os = "macos") {
            &["taskpolicy", "-b"]
        } else {
            &[]
        };
        let mut runs = vec![("2", &[][..]), ("4", &[][..])];
        if !late.is_empty() && name.starts_with("named-") {
            runs.push(("2", late));
        }
        for (workers, before) in runs {
            let mut run = match before {
                [first, rest @ ..] => {
                    let mut c = Command::new(first);
                    c.args(rest).arg(&exe);
                    c
                }
                [] => Command::new(&exe),
            };
            let begun = std::time::Instant::now();
            let out = run
                .env("NAZM_SCHEDULER", "pool")
                .env("NAZM_WORKERS", workers)
                .env_remove("NAZM_RESULT_REPORT")
                .output()
                .unwrap();
            let said = String::from_utf8_lossy(&out.stderr);
            let took = begun.elapsed();
            let case = format!("{name}, {workers} workers {before:?}, {took:?}: {said}");
            let named = said.matches("error[N0420]").count();
            if name.starts_with("named-") {
                assert_eq!((named, out.status.code()), (1, Some(2)), "{case}");
                let group = said.split("error[N0417]").next().unwrap();
                let waits = if name == "named-full" {
                    "a task sends on a channel at"
                } else {
                    "a task receives from a channel at"
                };
                assert!(group.contains(waits), "{case}");
                assert!(
                    group.contains("main waits for its scope's tasks at"),
                    "{case}"
                );
            } else {
                assert_eq!((named, out.status.code()), (0, Some(0)), "{case}");
            }
        }
    };
    std::thread::scope(|s| {
        for name in [
            "named-cross",
            "named-unclosed",
            "named-deep",
            "named-full",
            "quiet-slow",
            "quiet-through",
            "quiet-held",
            "quiet-borrowed",
            "quiet-join",
            "quiet-select",
            "quiet-supervised",
        ] {
            let check = &check;
            s.spawn(move || check(name));
        }
    });
}

/// A task that waits for standard input holds up no other (`toolchain/commands/tests/stdin-tasks`): until
/// 2027-01-01 it held its worker in the system's read, and the tasks that had started there waited for the input too.
/// Three tasks that share the input get every byte once; and a program is not called stuck while input may still come.
#[test]
fn a_task_that_waits_for_standard_input_holds_up_no_other() {
    use std::io::BufRead as _;
    use std::time::Duration;
    let work = tempfile::tempdir().unwrap();
    let dir = work.path();
    let built = std::thread::scope(|s| {
        ["nazm", "pl", "cg"]
            .map(|name| s.spawn(move || shipped(dir, name)))
            .map(|t| t.join().unwrap())
    });
    let program_of = |folder: &str, name: &str| {
        let exe = dir.join(format!("{name}{}", std::env::consts::EXE_SUFFIX));
        let out = Command::new(&built[0])
            .arg("build")
            .arg(root().join(format!("toolchain/commands/tests/{folder}/{name}.nz")))
            .arg("--out")
            .arg(&exe)
            .env("NAZM_LIBRARY", root().join("library"))
            .env("NAZM_PIPELINE", &built[1])
            .env("NAZM_NZCG", &built[2])
            .output()
            .unwrap();
        assert!(
            out.status.success(),
            "{}",
            String::from_utf8_lossy(&out.stderr)
        );
        exe
    };
    let start = |exe: &Path, scheduler: &str, workers: &str| {
        Command::new(exe)
            .env("NAZM_SCHEDULER", scheduler)
            .env("NAZM_WORKERS", workers)
            .env_remove("NAZM_RESULT_REPORT")
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .spawn()
            .unwrap()
    };
    let program = |name: &str| program_of("stdin-tasks", name);
    let (beside, shared, stuck) = (program("beside"), program("shared"), program("stuck"));
    let bytes: Vec<u8> = (0..=255).cycle().take(256 * 400).collect();
    let sum: u64 = bytes.iter().map(|b| u64::from(*b)).sum();
    for (scheduler, workers) in [("pool", "1"), ("pool", "4"), ("threads", "4")] {
        let case = format!("{scheduler}, {workers} workers");

        // The line comes while the input is open and silent.
        let mut child = start(&beside, scheduler, workers);
        let input = child.stdin.take().unwrap();
        let mut output = std::io::BufReader::new(child.stdout.take().unwrap());
        let (tell, told) = std::sync::mpsc::channel();
        std::thread::spawn(move || {
            let mut line = String::new();
            output.read_line(&mut line).unwrap();
            let _ = tell.send(line);
        });
        let line = told.recv_timeout(Duration::from_secs(20));
        drop(input);
        assert!(child.wait().unwrap().success(), "{case}");
        assert_eq!(line.unwrap().trim_end(), "others finished 1000", "{case}");

        // Input in pieces, the readers waiting between them.
        let mut child = start(&shared, scheduler, workers);
        let mut input = child.stdin.take().unwrap();
        for (i, piece) in bytes.chunks(4099).enumerate() {
            input.write_all(piece).unwrap();
            if i < 10 {
                std::thread::sleep(Duration::from_millis(5));
            }
        }
        drop(input);
        let out = child.wait_with_output().unwrap();
        assert_eq!(
            String::from_utf8_lossy(&out.stdout).trim_end(),
            format!("{sum} {}", bytes.len()),
            "{case}"
        );

        // Two tasks wait for ever: said once the input has ended, and not before.
        let mut child = start(&stuck, scheduler, workers);
        std::thread::sleep(Duration::from_millis(300));
        assert!(child.try_wait().unwrap().is_none(), "{case}");
        drop(child.stdin.take());
        let out = child.wait_with_output().unwrap();
        let said = String::from_utf8_lossy(&out.stderr);
        assert_eq!(out.status.code(), Some(2), "{case}: {said}");
        assert!(said.contains("N0417"), "{case}: {said}");
    }

    // Nor does one that waits for a named pipe opened by path, for a file's lock, or for a child.
    let program = |name: &str| program_of("waiting-tasks", name);
    let mut cases = vec![
        ("lock", program("lock"), "taken\nlet go\nhad\n"),
        (
            "child",
            program("child"),
            "127.0.0.1:80\nthe child ended with 0\n",
        ),
    ];
    if cfg!(unix) {
        let said = "a task beside the reader ended\n300000 bytes, sum 37494610\n";
        cases.push(("pipe", program("pipe"), said));
    }
    for (scheduler, workers) in [("pool", "1"), ("pool", "4"), ("threads", "4")] {
        for (name, exe, want) in &cases {
            let case = format!("{name}, {scheduler}, {workers} workers");
            let path = dir.join("waited-for");
            let _ = std::fs::remove_file(&path);
            if *name == "pipe" {
                let made = Command::new("mkfifo").arg(&path).status().unwrap();
                assert!(made.success());
            }
            let mut child = Command::new(exe)
                .arg(&path)
                .env("NAZM_SCHEDULER", scheduler)
                .env("NAZM_WORKERS", workers)
                .env_remove("NAZM_RESULT_REPORT")
                .stdin(Stdio::null())
                .stdout(Stdio::piped())
                .spawn()
                .unwrap();
            let end = std::time::Instant::now() + Duration::from_secs(60);
            while child.try_wait().unwrap().is_none() {
                if std::time::Instant::now() > end {
                    child.kill().unwrap();
                    panic!("{case}: still waiting after a minute");
                }
                std::thread::sleep(Duration::from_millis(20));
            }
            let out = child.wait_with_output().unwrap();
            let said = String::from_utf8_lossy(&out.stdout).replace('\r', "");
            assert_eq!(said, *want, "{case}");
        }
    }
}

/// Workspaces, advisories, signed registries, and that no package runs code when it is built
/// (`toolchain/commands/tests/packages.sh`).
#[cfg(any(target_os = "macos", target_os = "linux"))]
#[test]
fn packages_are_held_to_what_was_recorded_and_signed() {
    let work = tempfile::tempdir().unwrap();
    let dir = work.path();
    let built = std::thread::scope(|s| {
        ["nazm", "pl", "cg"]
            .map(|name| s.spawn(move || shipped(dir, name)))
            .map(|t| t.join().unwrap())
    });
    let ran = Command::new("bash")
        .arg(root().join("toolchain/commands/tests/packages.sh"))
        .arg(&built[0])
        .arg(dir.join("out"))
        .env("NAZM_LIBRARY", root().join("library"))
        .env("NAZM_PIPELINE", &built[1])
        .env("NAZM_NZCG", &built[2])
        .output()
        .unwrap();
    assert!(
        ran.status.success(),
        "{}{}",
        String::from_utf8_lossy(&ran.stdout),
        String::from_utf8_lossy(&ran.stderr)
    );
}

/// `@fuzz` functions: a value of every type, the smallest input that fails, inputs kept and run again
/// (`toolchain/commands/tests/fuzzing.sh`).
#[cfg(any(target_os = "macos", target_os = "linux"))]
#[test]
fn a_fuzz_function_gets_typed_inputs_and_its_failure_is_made_small() {
    let work = tempfile::tempdir().unwrap();
    let dir = work.path();
    let built = std::thread::scope(|s| {
        ["nazm", "pl", "cg"]
            .map(|name| s.spawn(move || shipped(dir, name)))
            .map(|t| t.join().unwrap())
    });
    let ran = Command::new("bash")
        .arg(root().join("toolchain/commands/tests/fuzzing.sh"))
        .arg(&built[0])
        .arg(dir.join("out"))
        .env("NAZM_LIBRARY", root().join("library"))
        .env("NAZM_PIPELINE", &built[1])
        .env("NAZM_NZCG", &built[2])
        .output()
        .unwrap();
    assert!(
        ran.status.success(),
        "{}{}",
        String::from_utf8_lossy(&ran.stdout),
        String::from_utf8_lossy(&ran.stderr)
    );
}

/// `--sanitize`: the faults of a program's C are reported, a correct program is quiet, and a race planted in the
/// runtime is seen (`toolchain/commands/tests/sanitize.sh`).
#[cfg(any(target_os = "macos", target_os = "linux"))]
#[test]
fn a_sanitized_program_reports_the_faults_of_its_c_and_no_others() {
    let work = tempfile::tempdir().unwrap();
    let dir = work.path();
    let built = std::thread::scope(|s| {
        ["nazm", "pl", "cg"]
            .map(|name| s.spawn(move || shipped(dir, name)))
            .map(|t| t.join().unwrap())
    });
    let ran = Command::new("bash")
        .arg(root().join("toolchain/commands/tests/sanitize.sh"))
        .arg(&built[0])
        .arg(dir.join("out"))
        .env("NAZM_LIBRARY", root().join("library"))
        .env("NAZM_PIPELINE", &built[1])
        .env("NAZM_NZCG", &built[2])
        .output()
        .unwrap();
    assert!(
        ran.status.success(),
        "{}{}",
        String::from_utf8_lossy(&ran.stdout),
        String::from_utf8_lossy(&ran.stderr)
    );
}

/// A call that gives a float where its failure is a bit beside the result (Windows x64): the generator's code
/// reads the bit, in `rax`, before the float goes through there; on Windows both backends' programs are run.
#[test]
fn a_float_result_is_not_taken_for_a_failure() {
    let work = tempfile::tempdir().unwrap();
    let dir = work.path();
    let built = std::thread::scope(|s| {
        ["nazm", "pl", "cg"]
            .map(|name| s.spawn(move || shipped(dir, name)))
            .map(|t| t.join().unwrap())
    });
    let program = root().join("toolchain/codegen/tests/programs/float_results.nz");
    let build = |args: &[&str], to: &Path| {
        let o = Command::new(&built[0])
            .args(["build", "--no-cache"])
            .args(args)
            .arg(to)
            .arg(&program)
            .env("NAZM_LIBRARY", root().join("library"))
            .env("NAZM_PIPELINE", &built[1])
            .env("NAZM_NZCG", &built[2])
            .output()
            .unwrap();
        assert!(o.status.success(), "{}", String::from_utf8_lossy(&o.stderr));
    };
    let objects = dir.join("objects");
    build(
        &[
            "--backend",
            "nazm",
            "--target",
            "x86_64-pc-windows-gnu",
            "--objects",
        ],
        &objects,
    );
    // `and eax, 1`, the bit read, and `movq rax, xmm0`, the float moved.
    let (bit, float): (&[u8], &[u8]) = (&[0x83, 0xe0, 0x01], &[0x66, 0x48, 0x0f, 0x7e, 0xc0]);
    let (mut first, mut late) = (0, 0);
    for object in std::fs::read_dir(&objects).unwrap() {
        let code = std::fs::read(object.unwrap().path()).unwrap();
        for at in 0..code.len() {
            let near = |from: usize, what: &[u8]| {
                code[from..code.len().min(from + 12)]
                    .windows(what.len())
                    .any(|w| w == what)
            };
            first += usize::from(code[at..].starts_with(bit) && near(at, float));
            late += usize::from(code[at..].starts_with(float) && near(at, bit));
        }
    }
    assert!(first > 5 && late == 0, "{first} in order, {late} not");
    if cfg!(windows) {
        let ran = ["llvm", "nazm"].map(|backend| {
            let exe = dir.join(format!("floats-{backend}.exe"));
            build(&["--backend", backend, "-o"], &exe);
            let o = Command::new(exe).output().unwrap();
            (o.status.code(), o.stdout, o.stderr)
        });
        assert!(!ran[0].1.is_empty() && ran[0] == ran[1], "{ran:?}");
    }
}

/// `nazm profile`: the counts of a run, and samples of programs whose time is known by how they are made
/// (`toolchain/commands/tests/profile.sh`).
#[cfg(any(target_os = "macos", target_os = "linux"))]
#[test]
fn a_profile_says_where_a_known_programs_time_went() {
    let work = tempfile::tempdir().unwrap();
    let dir = work.path();
    let built = std::thread::scope(|s| {
        ["nazm", "pl", "cg"]
            .map(|name| s.spawn(move || shipped(dir, name)))
            .map(|t| t.join().unwrap())
    });
    let ran = Command::new("bash")
        .arg(root().join("toolchain/commands/tests/profile.sh"))
        .arg(&built[0])
        .arg(dir.join("out"))
        .env("NAZM_LIBRARY", root().join("library"))
        .env("NAZM_PIPELINE", &built[1])
        .env("NAZM_NZCG", &built[2])
        .output()
        .unwrap();
    assert!(
        ran.status.success(),
        "{}{}",
        String::from_utf8_lossy(&ran.stdout),
        String::from_utf8_lossy(&ran.stderr)
    );
}

/// `nazm build --tasks-on-signal`: what the tasks of programs made for it do, asked while they run
/// (`toolchain/commands/tests/tasks.sh`).
#[cfg(any(target_os = "macos", target_os = "linux"))]
#[test]
fn a_running_program_says_what_its_tasks_do() {
    let work = tempfile::tempdir().unwrap();
    let dir = work.path();
    let built = std::thread::scope(|s| {
        ["nazm", "pl", "cg"]
            .map(|name| s.spawn(move || shipped(dir, name)))
            .map(|t| t.join().unwrap())
    });
    let ran = Command::new("bash")
        .arg(root().join("toolchain/commands/tests/tasks.sh"))
        .arg(&built[0])
        .arg(dir.join("out"))
        .env("NAZM_LIBRARY", root().join("library"))
        .env("NAZM_PIPELINE", &built[1])
        .env("NAZM_NZCG", &built[2])
        .output()
        .unwrap();
    assert!(
        ran.status.success(),
        "{}{}",
        String::from_utf8_lossy(&ran.stdout),
        String::from_utf8_lossy(&ran.stderr)
    );
}

/// `nazm build --crash-reports` and `nazm crash`: each way a program ends badly, read back, and nothing of the
/// program's in the file (`toolchain/commands/tests/crash.sh`).
#[cfg(any(target_os = "macos", target_os = "linux"))]
#[test]
fn a_crash_leaves_a_report_without_values() {
    let work = tempfile::tempdir().unwrap();
    let dir = work.path();
    let built = std::thread::scope(|s| {
        ["nazm", "pl", "cg"]
            .map(|name| s.spawn(move || shipped(dir, name)))
            .map(|t| t.join().unwrap())
    });
    let ran = Command::new("bash")
        .arg(root().join("toolchain/commands/tests/crash.sh"))
        .arg(&built[0])
        .arg(dir.join("out"))
        .env("NAZM_LIBRARY", root().join("library"))
        .env("NAZM_PIPELINE", &built[1])
        .env("NAZM_NZCG", &built[2])
        .output()
        .unwrap();
    assert!(
        ran.status.success(),
        "{}{}",
        String::from_utf8_lossy(&ran.stdout),
        String::from_utf8_lossy(&ran.stderr)
    );
}

/// A `--debug` program in lldb or gdb: each kind of variable is what the program made it
/// (`toolchain/commands/tests/debugger.sh`); skipped where there is neither.
#[cfg(any(target_os = "macos", target_os = "linux"))]
#[test]
fn a_debugger_shows_every_kind_of_variable() {
    let work = tempfile::tempdir().unwrap();
    let dir = work.path();
    let built = std::thread::scope(|s| {
        ["nazm", "pl", "cg"]
            .map(|name| s.spawn(move || shipped(dir, name)))
            .map(|t| t.join().unwrap())
    });
    let ran = Command::new("bash")
        .arg(root().join("toolchain/commands/tests/debugger.sh"))
        .arg(&built[0])
        .arg(dir.join("out"))
        .env("NAZM_LIBRARY", root().join("library"))
        .env("NAZM_PIPELINE", &built[1])
        .env("NAZM_NZCG", &built[2])
        .output()
        .unwrap();
    assert!(
        ran.status.success(),
        "{}{}",
        String::from_utf8_lossy(&ran.stdout),
        String::from_utf8_lossy(&ran.stderr)
    );
}

/// `nazm fix --from`: programs of earlier releases brought to this one, which runs them as those did
/// (`toolchain/commands/tests/upgrade.sh`).
#[cfg(any(target_os = "macos", target_os = "linux"))]
#[test]
fn a_program_of_an_earlier_nazm_is_brought_here() {
    let work = tempfile::tempdir().unwrap();
    let nazm = shipped(work.path(), "nazm");
    let ran = Command::new("bash")
        .arg(root().join("toolchain/commands/tests/upgrade.sh"))
        .arg(&nazm)
        .arg(work.path().join("out"))
        .env("NAZM_LIBRARY", root().join("library"))
        .output()
        .unwrap();
    assert!(
        ran.status.success(),
        "{}{}",
        String::from_utf8_lossy(&ran.stdout),
        String::from_utf8_lossy(&ran.stderr)
    );
}

/// An editor at work with `nazm lsp`: inlay hints, laying out, and no edit or question that ends the
/// server (`toolchain/commands/tests/lsp-editing.py`).
#[cfg(any(target_os = "macos", target_os = "linux"))]
#[test]
fn an_editor_keeps_its_language_server() {
    let work = tempfile::tempdir().unwrap();
    let nazm = shipped(work.path(), "nazm");
    let tour = root().join("examples/tour");
    let mut files: Vec<_> = std::fs::read_dir(tour)
        .unwrap()
        .map(|f| f.unwrap().path())
        .filter(|f| f.extension().is_some_and(|e| e == "nz"))
        .collect();
    files.sort();
    files.truncate(12);
    for (what, files) in [("shown", &[][..]), ("edited", &files[..])] {
        let ran = Command::new("python3")
            .arg("-I")
            .arg(root().join("toolchain/commands/tests/lsp-editing.py"))
            .arg(&nazm)
            .arg(work.path().join(what))
            .arg(what)
            .args(files)
            .env("NAZM_LIBRARY", root().join("library"))
            .output()
            .unwrap();
        assert!(
            ran.status.success(),
            "{}{}",
            String::from_utf8_lossy(&ran.stdout),
            String::from_utf8_lossy(&ran.stderr)
        );
    }
}

/// `--sandbox`: each attack gets through without it and is stopped with it, from Nazm, from C and from a
/// child program (`toolchain/commands/tests/sandbox.sh`).
#[cfg(any(target_os = "macos", target_os = "linux"))]
#[test]
fn a_sandboxed_program_keeps_to_what_main_takes() {
    let work = tempfile::tempdir().unwrap();
    let dir = work.path();
    let built = std::thread::scope(|s| {
        ["nazm", "pl", "cg"]
            .map(|name| s.spawn(move || shipped(dir, name)))
            .map(|t| t.join().unwrap())
    });
    // `NAZM_CLANG` by the same tools, which take minutes to build (`openspec/changes/windows-linker`, D1).
    for script in ["sandbox", "named-clang"] {
        let ran = Command::new("bash")
            .arg(root().join(format!("toolchain/commands/tests/{script}.sh")))
            .arg(&built[0])
            .arg(dir.join(script))
            .env("NAZM_LIBRARY", root().join("library"))
            .env("NAZM_PIPELINE", &built[1])
            .env("NAZM_NZCG", &built[2])
            .output()
            .unwrap();
        let said = String::from_utf8_lossy(&ran.stdout);
        assert!(
            ran.status.success(),
            "{said}{}",
            String::from_utf8_lossy(&ran.stderr)
        );
    }
}

/// The same on Windows, whose cases are built by one script and run by another.
#[cfg(windows)]
#[test]
fn a_sandboxed_program_keeps_to_what_main_takes_on_windows() {
    let work = tempfile::tempdir().unwrap();
    let dir = work.path();
    let built = std::thread::scope(|s| {
        ["nazm", "pl", "cg"]
            .map(|name| s.spawn(move || shipped(dir, name)))
            .map(|t| t.join().unwrap())
    });
    let out = dir.join("out");
    // Git's: the one a bare name finds first is the Linux subsystem's.
    let bash = Path::new(r"C:\Program Files\Git\bin\bash.exe");
    let made = Command::new(bash)
        .arg(root().join("toolchain/commands/tests/sandbox-windows.sh"))
        .args([&built[0], &out])
        .env("CC", "gcc")
        .env("NAZM_LIBRARY", root().join("library"))
        .env("NAZM_PIPELINE", &built[1])
        .env("NAZM_NZCG", &built[2])
        .output()
        .unwrap();
    let text = |o: &Output| {
        String::from_utf8_lossy(&o.stdout).into_owned() + &String::from_utf8_lossy(&o.stderr)
    };
    assert!(made.status.success(), "{}", text(&made));
    let ran = Command::new("powershell")
        .args(["-NoProfile", "-ExecutionPolicy", "Bypass", "-File"])
        .arg(out.join("run.ps1"))
        .output()
        .unwrap();
    assert!(ran.status.success(), "{}", text(&ran));
}

/// `nazm test`'s other orders of tasks (`toolchain/commands/tests/schedules.sh`): programs that are wrong in one order only.
#[cfg(unix)]
#[test]
fn a_test_is_tried_in_other_orders() {
    let work = tempfile::tempdir().unwrap();
    let nazm = shipped(work.path(), "nazm");
    let ran = Command::new("bash")
        .arg(root().join("toolchain/commands/tests/schedules.sh"))
        .arg(&nazm)
        .env("NAZM_LIBRARY", root().join("library"))
        .output()
        .unwrap();
    assert!(
        ran.status.success(),
        "{}{}",
        String::from_utf8_lossy(&ran.stdout),
        String::from_utf8_lossy(&ran.stderr)
    );
}

/// `nazm test --coverage` (`toolchain/commands/tests/coverage.sh`): programs whose counts were made by hand.
#[cfg(unix)]
#[test]
fn coverage_is_what_was_counted_by_hand() {
    let work = tempfile::tempdir().unwrap();
    let nazm = shipped(work.path(), "nazm");
    let ran = Command::new("bash")
        .arg(root().join("toolchain/commands/tests/coverage.sh"))
        .arg(&nazm)
        .env("NAZM_LIBRARY", root().join("library"))
        .output()
        .unwrap();
    assert!(
        ran.status.success(),
        "{}{}",
        String::from_utf8_lossy(&ran.stdout),
        String::from_utf8_lossy(&ran.stderr)
    );
}

/// What the language gained after the seed was frozen: every case interpreted, built by each backend and compared with
/// what it must write, or refused with exactly its errors (`tests/language`).
#[cfg(unix)]
#[test]
fn the_language_the_seed_does_not_have() {
    let work = tempfile::tempdir().unwrap();
    let dir = work.path();
    let built = std::thread::scope(|s| {
        ["nazm", "pl", "cg"]
            .map(|name| s.spawn(move || shipped(dir, name)))
            .map(|t| t.join().unwrap())
    });
    let ran = Command::new("bash")
        .arg(root().join("tests/language/run.sh"))
        .arg(&built[0])
        .env("NAZM_LIBRARY", root().join("library"))
        .env("NAZM_PIPELINE", &built[1])
        .env("NAZM_NZCG", &built[2])
        .output()
        .unwrap();
    assert!(
        ran.status.success(),
        "{}{}",
        String::from_utf8_lossy(&ran.stdout),
        String::from_utf8_lossy(&ran.stderr)
    );
}
