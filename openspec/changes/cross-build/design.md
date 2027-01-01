# Design

## What was tried first (2027-01-01, macOS aarch64)
A program of one line, built with `--objects` for each target, linked by hand with LLD 23 and run:

| Target | Linked with | Ran on |
| --- | --- | --- |
| aarch64 Linux | Debian's C library files; then files of our own | Debian 13 and Debian 10 (glibc 2.28), containers |
| x86_64 Linux | the same two ways | Debian 13 `linux/amd64` container, emulated |
| x86_64 Windows | the llvm-mingw files the Windows archive carries | Windows 10, a PC |
| aarch64 and x86_64 macOS | a symbol list of 15 names, no Apple SDK | this Mac, x86_64 under Rosetta |

So no target lacks more than a linker and a few kilobytes of names. Not yet tried: tasks, sockets, TLS, a large
program, and any host but macOS.

## D1. Linux: names, not glibc's files
The kit has a start file (`_start`, which hands `__libc_start_main` our own walk of `.init_array`) and, for `libc.so.6`,
`libm.so.6`, `libpthread.so.0` and `libgcc_s.so.1`, a shared object that holds only names and their versions. The program
loads the real libraries of the machine it runs on.
- Each name has the version of an old glibc, 2.28 (2018), so that the program runs on old and new systems. All its
  names, about 3,500 an architecture, were read once (`scripts/cross-kits/names.py`) into a text in the repository; the
  objects are made from the text (`make.py`), the same bytes each time.
- One name is newer: `posix_spawn_file_actions_addchdir_np`, glibc 2.29 (2019). A program that starts others needs that
  one; the loader says so on an older system. Any other runs on 2.28.
- `stat`, `lstat`, `fstat`, `fstatat` and `atexit` have no shared symbol before 2.33. The start file has its own, which call
  the functions glibc's static part called.
- The 128-bit arithmetic `clang` calls by name comes from `libgcc_s.so.1`, which every program needs for unwinding anyway.
- Rejected: glibc's own `crt1.o`, `libc_nonshared.a` and `libc.so.6`. They bind a program to the version they came from,
  and are LGPL files to ship.
- Rejected for now: a static link with musl. It is another C library under the runtime, and needs a target of its own.

## D2. macOS: a symbol list
A text stub (`.tbd`) of `libSystem.B.dylib` with the names the runtime calls, written by us. LLD signs an arm64 program
ad hoc, which macOS requires. A distributed program still needs its maker's own signature; so it does today.

## D3. Windows: the files of `windows-linker`
The libraries the Windows archive already carries (`scripts/windows-cc/FILES.txt`), without its programs.

## D4. The linker
LLD links all three formats. In order: `NAZM_LLD`, an absolute path, where a wrong one is an error; the archive's
`libexec/nazm/cc/bin`; LLD on `PATH`. It is started directly: `clang`'s own choice of start files and libraries differs by host,
and the kit says what they are. llvm-mingw publishes the pinned release for macOS, and for Linux on both
architectures, as it does for Windows, so one project supplies every host. Shipping it for macOS and Linux makes their
archives larger: `lld` and `libLLVM` are 73 to 84 MB, 29 to 33 MB packed (2027-01-01), the kits 9 MB, 2 MB packed. They are shipped: without them a user
finds LLD and makes the kits by hand, which is the cost this change is to remove. `scripts/cross-kits/LLD.txt` pins the files.

The objects still come from `clang` (or Nazm's own generator), which every host has or is told to install.

## D5. What is refused
By name, before anything is compiled: TLS for another system until its libraries' names are in the kit; `--shared` and
`--debug` until each is tested, and `--release`, as before; a kit that lacks a file. Its digests are for `nazm doctor` and the
provenance record: the other files beside `nazm` are not digested on every build either. A `--link` object that needs a name the
kit lacks fails the link, and the message says so.

## D6. Open
- Atomics that `clang` calls out of line on aarch64 Linux (`__aarch64_*`) are in no shared library.
- The licence of each shipped file, with the points already open in `windows-linker`.
