# Design: the Windows archive's own compiler and linker

## D1. Which driver
`cc_driver` in `toolchain/commands/cc.nz` is asked by every command that starts one (`build`, `run`, `test`,
`runtime build`, `accel`, `doctor`); the word `"clang"` is spawned nowhere else.

1. `NAZM_CLANG`, on every host. It must be the absolute path of a file. Anything else is an error, status 4, before any work:
   a user who named a compiler must not get another one unnoticed.
2. On a Windows host building for `x86_64-pc-windows-gnu`, `cc\bin\clang.exe` in the directory the stages are in
   (`NAZM_LIBEXEC`, else beside `bin`), when it is there. It comes before `PATH`: a PC's own clang is often Microsoft's or
   an old one, which cannot link this target, and the archive was tested with its own.
3. `clang` from `PATH`, as before.

Other targets on a Windows host keep `PATH`'s clang: the archive's has no runtime libraries or sysroot for them.

- **The cache key.** The key already holds the driver's version line and its resolved arguments. Two copies of one version
  could share objects, so the driver's path joins the arguments when it is not `PATH`'s. Without `NAZM_CLANG` the
  keys on macOS and Linux are what they were.
- **Provenance** names the archive's own as `libexec/nazm/cc/bin/clang.exe`, not by where it was unpacked, so two users'
  records agree; `NAZM_CLANG`'s by its path; `PATH`'s as `clang`, as before.
- **Separators.** The path is given with `\`. The runtime takes a program named with `/` and run in another directory
  to be relative to it, and `C:/x/clang.exe` is not.

## D2. What is taken
`scripts/windows-cc/FILES.txt` lists 70 files of 9,053. Unpacked 144 MB, 54 MB in a `tar.gz`; before trimming the
libraries, 191 MB and 60 MB.

- **Programs**: `clang.exe` (llvm-mingw's starter), `clang-23.exe`, `ld.lld.exe`, the four DLLs they load, two
  configuration files. They are 135 MB of the 144.
- **What every link names**: compiler-rt's builtins, three start files, eleven libraries the driver adds.
- **What `nazm build` adds**: `ws2_32`, `bcrypt`; `secur32`, `crypt32`, `ncrypt` for TLS; `userenv` for the sandbox.
- **For a user's `extern "C"`**: the six more CMake links by default for MinGW, and 35 for graphics, sound, files,
  networks, devices and processes. Import libraries are small, 8.7 MB for all of the directory, and one that is missing
  would send the user back to llvm-mingw.
- **Left out**: headers (`nazm build` compiles LLVM's text, never C), the C++ library, the debugger and every other tool,
  the sanitizers, other architectures, `libwinpthread-1.dll` (nothing here loads it).

## D3. How it gets in
`scripts/release-archive.sh --windows-cc ZIP` runs `scripts/windows-cc/copy.py`, which checks the ZIP's SHA-256 against
the pinned one, through the same open file it then reads, and copies the listed files. Nothing is downloaded by a
script. The digest was compared with the release's own, and every file with a copy installed on a test PC from an
earlier download. `SELFBUILD.txt` names the source and has a `bundled` line for each file;
`scripts/verify-selfbuild.sh` checks them and refuses any other file there.

Not chosen: building clang ourselves (a second toolchain to keep), and downloading at first use (a build would need the
network, and a script that fetches programs is a thing to attack).

## D4. Licences
`LICENSES.txt` goes beside the files, with the full texts from the archive and, for parts whose text it lacks, from the
same commits upstream. `THIRD-PARTY-NOTICES.md` is generated from `Cargo.lock` and is not the place for it.

For the copyright holder:
1. A program built here holds parts of MinGW-w64's runtime and winpthreads (MIT, BSD, ZPL), whose notices ask to go
   with a binary. That was so with llvm-mingw too; now Nazm ships them.
2. Import libraries and `libuuid.a` are made from MinGW-w64's definition files and headers. `COPYING.MinGW-w64.txt` also
   speaks of parts under the GPL and LGPL; none of the files taken was found to come from them.
3. llvm-mingw's ZIP does not hold its own ISC text; it was taken from its repository.

## D5. Tests
- `toolchain/commands/tests/bundled-windows.ps1`, on a Windows PC, `Path` being `bin` and `System32`, in a folder with a
  space in its name.
- `toolchain/commands/tests/named-clang.sh`, on macOS and Linux: `NAZM_CLANG`.
- `toolchain/selfbuild/tests/release-archive.sh`: the archive and its refusals.

**A path with a letter outside ASCII.** `read_file`, `write_file` and `file_exists` called C's `fopen`, which on Windows
reads a path in the machine's code page, so no program of Nazm's opened such a file, `nazm` itself included (`N0407`); every
Windows release so far has it. `windows_paths` (`toolchain/pipeline/rtgen.nz`) makes the call one that widens the path and
calls `_wfopen`, as the `os_` calls do. Only the Windows runtime's text changes.
