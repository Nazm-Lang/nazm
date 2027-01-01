# Getting started

From nothing to a checked, tested, formatted, natively compiled program and a small package,
in about ten minutes. Every program on this page is real Nazm (the 1.0 draft, toolchain 0.13.2), and every command shown
with its output is run by `crates/nazm-cli/tests/release_examples.rs`, which fails if this page
stops being true.

## 1. Install the toolchain

On macOS, install the prebuilt toolchain with Homebrew:

```sh
brew install nazm-lang/tap/nazm
nazm --version
```

or download the archive for your machine and `SHA256SUMS` from the
[release page](https://github.com/Nazm-Lang/nazm/releases/tag/v0.13.2), check the digest, unpack,
and put `bin/nazm` on `PATH`: `nazm-aarch64-apple-darwin.tar.gz` for an Apple Silicon Mac,
`nazm-x86_64-apple-darwin.tar.gz` for an Intel Mac, `nazm-x86_64-pc-windows-gnu.tar.gz` for
Windows. On a Mac the binary is ad hoc signed and not notarized, so clear the quarantine flag once
(`docs/user/releases/0.13.2.md`, *Installing*). Either way, `nazm build` also needs `clang`: on
macOS the Xcode command-line tools provide it (`xcode-select --install`); on Linux, install your
distribution's `clang` package.
A program that speaks TLS (`@std/tls`, or an `https` URL) also links OpenSSL 3 from the system:
`brew install openssl@3` on macOS; on Linux the distribution's `libssl3`, almost always present.

**Check your download.** With the archive and `SHA256SUMS` in one directory, `shasum -a 256 --ignore-missing -c SHA256SUMS`
(`sha256sum` on Linux) says `OK` beside the archive's name. That finds a broken download, not a forged one. Releases up to
0.13.2 are not signed. For a signed release, `scripts/verify-release.sh DIR IDENTITY ISSUER` in the repository checks the
signature, each archive and how it was built; it needs [cosign](https://docs.sigstore.dev/cosign/system_config/installation/),
and the signer's identity and issuer are in `SECURITY.md`, never in the download.

**Or build it from source.** You need the Rust toolchain pinned in `rust-toolchain.toml` (rustup installs it on first use)
and `clang`, as above.

```sh
git clone https://github.com/Nazm-Lang/nazm
cd nazm
cargo build --release -p nazm-cli
export PATH="$PWD/target/release:$PATH"
nazm --version
```

`cargo install --path crates/nazm-cli --locked` puts `nazm` in `~/.cargo/bin` instead. The binary
carries the standard library inside it, so it needs no installation directory.

### On Windows (x86_64)

`nazm run --interpret`, `check`, `fmt` and `test --interpret-only` need nothing beside `nazm.exe`.
`nazm build`, and `run` and `test` without `--interpret`, need clang and a linker for MinGW-w64
(`x86_64-pc-windows-gnu`); Microsoft's SDK and C runtime are not used.

**From the release after 0.13.2**, the archive carries both, in `libexec\nazm\cc`, taken from llvm-mingw. Unpack
it, put its `bin` on `PATH`, and `nazm doctor` says which clang it uses. A clang that is on `PATH` is not used.
To use another, set `NAZM_CLANG` to its absolute path. To call a Windows library from
`extern "C"`, name its import library, which is there too: `--link
C:\nazm\libexec\nazm\cc\x86_64-w64-mingw32\lib\libgdi32.a`, with the folder you unpacked into. There are no C
headers: Nazm does not compile C.

**With 0.13.2 and earlier, or a `nazm` you built yourself**, install llvm-mingw — no installer, no administrator:

1. Download the `ucrt-x86_64` zip of the latest release from
   <https://github.com/mstorsjo/llvm-mingw/releases> (checked with 20261006, LLVM 23.1.3) and
   compare its SHA-256 with the digest the release page shows.
2. Unpack it anywhere your account may write, for example in PowerShell:
   `Expand-Archive llvm-mingw-20261006-ucrt-x86_64.zip -DestinationPath $HOME\nazm-tools`.
3. Put its `bin` directory on `PATH` — for one session,
   `$env:PATH = "$HOME\nazm-tools\llvm-mingw-20261006-ucrt-x86_64\bin;$env:PATH"`, or in your
   account's environment variables to keep it.
4. `nazm doctor` says whether clang links a program and which versions it found; what is missing,
   it names.

`nazm build hello.nz` then writes `hello.exe`. A program that speaks TLS uses Windows' own engine,
SChannel; nothing more is installed.

### On Linux (aarch64, x86_64)

`nazm build`, and `run` and `test` without `--interpret`, need `clang` and the C library's headers:
`sudo apt install clang libc6-dev` on Debian or Ubuntu, `sudo dnf install clang glibc-devel` on
Fedora; glibc 2.38 or later. `nazm build --release` on Linux writes a stripped, position-independent
executable with full RELRO and a non-executable stack; it is not signed, since Linux has no
counterpart to macOS's ad hoc signature. The toolchain has built itself on
`aarch64-unknown-linux-gnu`; its `x86_64-unknown-linux-gnu` build has run only under emulation so far (`docs/user/support.md` says where).

## 2. A first program

Create `hello.nz`:

<!-- file: hello.nz -->
```nazm
fn main() {
    println("Hello, Nazm!")
}
```

`main` is the entry point. Printing needs the authority to write to the standard streams, an
`OutCap`: nothing in Nazm reaches the outside world without such a value, and the only place one
comes from is `main`'s parameters. A `main` that writes neither an `OutCap` nor an `IoCap` is
given one named `out`, so this one may print; every other authority — files, the network,
processes, the clock — is written as a parameter. A `main` written with a result, `-> Int`, ends
the program with that `Int` as its exit status.

<!-- run -->
```console
$ nazm run hello.nz
Hello, Nazm!
```

`nazm run` compiles the program and runs it, ending with its exit status; `nazm run --interpret`
runs it in the interpreter instead, which is slower and is what the tests compare every compiled
program against.

## 3. Check it

`nazm check` type-checks without running anything. The next program has a mistake on purpose, to
show how Nazm explains one: it writes a file, and its `main` does not ask for the authority to.
Printing comes with `main`; files do not:

<!-- file: nocap.nz -->
```nazm
fn main() -> Int {
    write_file("hello.txt", "Hello, Nazm!\n");
    0
}
```

<!-- run -->
```console
$ nazm check hello.nz
ok
$ nazm check nocap.nz  # fails
error[N0369]: the built-in `write_file` requires `IoCap` authority, and `main` holds no `IoCap` here
  --> nocap.nz:2:5
  |
2 |     write_file("hello.txt", "Hello, Nazm!\n");
  |     ^^^^^^^^^^ `write_file` is authorised by an `IoCap`
  = help: authority is a value: give `main` an `IoCap` parameter and have each caller pass one. The only source of one is `main`'s parameters
nazm: 1 error
```

The help line says what to do: give `main` an `IoCap` parameter. This is the corrected program:

<!-- file: withcap.nz -->
```nazm
fn main(io: IoCap) -> Int {
    write_file("hello.txt", "Hello, Nazm!\n");
    0
}
```

<!-- run -->
```console
$ nazm check withcap.nz
ok
$ nazm run withcap.nz
$ cat hello.txt
Hello, Nazm!
```

Run this one on your own computer: a web browser has no files for it to write. The first line of
`main` now tells every reader that the program may use files.

Every diagnostic has a stable code; `nazm check --json` prints the same thing as
`nazm.diagnostic/1` for tools.

## 4. Build a native executable

`nazm build` compiles the same program to a native executable you keep, where `nazm run` throws its
own away. It needs no interpreter and no `nazm` at run time. It produces the same output:

<!-- run -->
```console
$ nazm build hello.nz -o hello
authority: OutCap (given to main): prints to standard output and error
hello
$ ./hello
Hello, Nazm!
```

The `authority:` line says what the program may touch — here only the screen, which `main` is
given without asking; files, the network or other programs would each be named, because each must
be written in `main`'s signature. There are two code generators, held to the same results. LLVM is the default
for a program of this size; Nazm's own generates code without clang's optimiser, for quick
unoptimised builds:

```sh
nazm build hello.nz -o hello-fast --backend nazm
./hello-fast
```

## 5. Test it

`nazm test DIR` runs every `NAME.nz` that has a `NAME.expected` beside it, interpreted **and**
compiled, and requires both to print exactly what the `.expected` file says — what the program
prints, then `main`'s result, which a test reads as `NAZM_RESULT_REPORT` writes it:

<!-- file: checks/double.nz -->
```nazm
fn double(n: Int) -> Int {
    n * 2
}

fn main() -> Int {
    double(21)
}
```

<!-- file: checks/double.expected -->
```text
42
```

<!-- run -->
```console
$ nazm test checks
ok    double
nazm: 1 of 1 passed
```

## 6. Format it

There is one layout. `nazm fmt --check` reports a file that differs from it; `nazm fmt` rewrites
the file.

<!-- file: messy.nz -->
```nazm
fn  add(a:Int,b:Int)->Int{a+b}
fn main()->Int{add(2,   3)}
```

<!-- run -->
```console
$ nazm fmt --check messy.nz  # fails
messy.nz
nazm: 1 file would change; run `nazm fmt` without --check
$ nazm fmt messy.nz
messy.nz
nazm: 1 of 1 file rewritten
$ cat messy.nz
fn add(a: Int, b: Int) -> Int { a + b }
fn main() -> Int { add(2, 3) }
```

## 7. More than one file

A file is a module. `use "FILE";` makes the definitions that file marks `pub` nameable here;
everything else in it stays private.

<!-- file: geometry.nz -->
```nazm
pub struct Rect {
    w: Int,
    h: Int,
}

pub fn area(r: Rect) -> Int {
    r.w * r.h
}
```

<!-- file: main.nz -->
```nazm
use "geometry.nz";

fn main() {
    println(area(Rect(w: 6, h: 7)))
}
```

<!-- run -->
```console
$ nazm run main.nz
42
```

## 8. A package

A program that grows past a few files becomes a package: a `nazm.toml` beside `src/`. `nazm init`
writes one from a template — `cli`, `library`, `server`, `embedded`, `wasm` or `contract` — with a
module, a test and a README:

<!-- run -->
```console
$ nazm init demo --template cli
nazm: created `demo` from the `cli` template (6 files); its README.md says what to run
$ nazm run demo
hello, world
$ nazm test demo/tests
ok    greet
nazm: 1 of 1 passed
$ nazm lock demo
nazm: wrote demo/nazm.lock (1 package)
$ nazm build demo -o demo/demo --locked
authority: IoCap: files, arguments, the terminal and the process's exit
demo/demo
$ ./demo/demo
hello, world
```

`nazm lock` pins every package the program uses, by version and BLAKE3 digest, and `--locked`
refuses to build against anything else. Dependencies are written `use "NAME:path.nz";` and
declared in `nazm.toml`; see `docs/user/spec.md`, *Packages*. Several packages in one repository share a
lockfile through a `nazm-workspace.toml` (*Workspaces*), and `nazm audit` looks the locked ones up in a database
of security advisories.

## Where next

- [`examples/tour/`](../../examples/tour/) — records and enums, `Result` and `?`, generics,
  closures and function values, traits, and tasks with declared effects and a `SpawnCap`, each
  checked, run and built under both backends by the test suite;
  [`examples/worker-pool.nz`](../../examples/worker-pool.nz) for a larger concurrent program.
- [`guide.md`](guide.md) — the language, a page per idea.
- [`spec.md`](spec.md) — what each construct means, exactly.
- [`support.md`](support.md) — targets and optional features, and what is verified on each.
- [`limitations.md`](limitations.md) — what Nazm does not do.
