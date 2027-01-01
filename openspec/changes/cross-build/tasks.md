# Tasks

## 1. Kits
- [x] 1.1 One program linked for every release target from macOS by hand, and run (design, *What was tried first*)
- [x] 1.2 The names every runtime part and the toolchain's own programs need, per target
- [x] 1.3 Linux kits: the text of names and versions, the start files, the maker; the same bytes each time
- [x] 1.4 macOS kits: the symbol list, both architectures
- [x] 1.5 Windows kit: the libraries of `windows-linker`

## 2. The link
- [x] 2.1a `NAZM_KITS`, `NAZM_LLD` and the choice of linker
- [ ] 2.1b `nazm doctor` names them
- [x] 2.2 `nazm build --target T` links with a kit; the refusals of D5
- [ ] 2.3 The object cache key and the provenance record name the linker and the kit

## 3. Hosts
- [x] 3.1 From macOS
- [x] 3.2 From aarch64 Linux
- [ ] 3.2b From x86_64 Linux
- [x] 3.3 From Windows: built in CI for the two Linux and the two macOS targets, 2027-01-01; running them there is 4.2

## 4. Tests
- [x] 4.1 `cross-build.sh`: 59 programs of the corpus (tasks, failures, memory), and nine refusals. Run 2027-01-01: from macOS
  on Debian 13 and x86_64 Debian (emulated), and by hand before the script on Debian 10 and Windows 10; from aarch64 Linux on both macOS architectures
- [ ] 4.1b Programs that use files, sockets and child programs, run the same way
- [ ] 4.2 CI: build on each host, run on each target; x86_64 Linux on a real machine (the jobs are written; not run yet)
- [x] 4.3 Nazm's own `nazm`, `pl` and `cg`, cross-built on macOS for aarch64 Linux, ran `cross-build.sh` there
- [x] 4.4 Mutation entries: 4, each applied by hand and caught (2027-01-01)

## 5. Closing
- [ ] 5.1 Archives carry the kits and the linker; sizes; licences, for the copyright holder
- [x] 5.2 User documents, limitations, decisions log; again when the archives carry the kits
