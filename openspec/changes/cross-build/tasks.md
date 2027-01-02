# Tasks

## 1. Kits
- [x] 1.1 One program linked for every release target from macOS by hand, and run (design, *What was tried first*)
- [x] 1.2 The names every runtime part and the toolchain's own programs need, per target
- [x] 1.3 Linux kits: the text of names and versions, the start files, the maker; the same bytes each time
- [x] 1.4 macOS kits: the symbol list, both architectures
- [x] 1.5 Windows kit: the libraries of `windows-linker`

## 2. The link
- [x] 2.1a `NAZM_KITS`, `NAZM_LLD` and the choice of linker
- [x] 2.1b `nazm doctor` says what it can link for, with which LLD, and which kit is damaged
- [x] 2.2 `nazm build --target T` links with a kit; the refusals of D5
- [x] 2.3 The provenance record names the linker and the kit (`cross_link`). The object cache needs neither: it holds objects, and every
  build links again (`cross-build.sh`, *a linker that fails*)

## 3. Hosts
- [x] 3.1 From macOS
- [x] 3.2 From aarch64 Linux
- [x] 3.2b From x86_64 Linux: CI's `cross-build (ubuntu-latest, x86_64-unknown-linux-gnu, …)` builds for every other target there and `cross-run` runs them
  on each, green 2027-01-02
- [x] 3.2c Between the two Linux architectures: a kit where there is one. CI's first run found that the host's `clang` was
      asked, which links only where the distribution's cross tools are. Those are still used where there is no kit, and for
      `--debug`, `--release` and TLS, which a kit does not do. Run from aarch64 to x86_64 in a container: 69 programs, all
      as expected but one line of `children`, where the emulator says a program that is not there was started
- [x] 3.3 From Windows: built in CI for the two Linux and the two macOS targets, 2027-01-01; running them there is 4.2

## 4. Tests
- [x] 4.1 `cross-build.sh`: 59 programs of the corpus (tasks, failures, memory), and nine refusals. Run 2027-01-01: from macOS
  on Debian 13 and x86_64 Debian (emulated), and by hand before the script on Debian 10 and Windows 10; from aarch64 Linux on both macOS architectures
- [x] 4.1b Programs that use files, sockets and child programs, run the same way (`tests/cross/`). On emulated x86_64 Linux a missing program
  seems to start, as `posix_spawnp` from C does there: an emulator's fault
- [x] 4.2 CI: build on each host, run on each target; x86_64 Linux on a real machine: green for the change's first pull request, 2027-01-01
- [x] 4.3 Nazm's own `nazm`, `pl` and `cg`, cross-built on macOS for aarch64 Linux, ran `cross-build.sh` there
- [x] 4.4 Mutation entries: 4, each applied by hand and caught (2027-01-01)

## 5. Closing
- [x] 5.1a Archives carry the kits and the linker (`--kits`, `--cross-lld`), verified and in the provenance statement; sizes (D4)
- [ ] 5.1b The copyright holder agrees to the licences of the files (`docs/user/licensing.md`), before the first release with them
- [x] 5.2 User documents, limitations, decisions log; again when the archives carry the kits
