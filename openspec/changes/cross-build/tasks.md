# Tasks

## 1. Kits
- [x] 1.1 One program linked for every release target from macOS by hand, and run (design, *What was tried first*)
- [x] 1.2 The names every runtime part and the toolchain's own programs need, per target
- [x] 1.3 Linux kits: the text of names and versions, the start files, the maker; the same bytes each time
- [x] 1.4 macOS kits: the symbol list, both architectures
- [x] 1.5 Windows kit: the libraries of `windows-linker`

## 2. The link
- [ ] 2.1 `NAZM_LLD` and the choice of linker; `nazm doctor` names it and the kits
- [ ] 2.2 `nazm build --target T` links with a kit, in every profile; refusals of D5
- [ ] 2.3 The object cache key and the provenance record name the linker and the kit

## 3. Hosts
- [ ] 3.1 From macOS
- [ ] 3.2 From Linux, both architectures
- [ ] 3.3 From Windows

## 4. Tests
- [ ] 4.1 The corpus, tasks, files, sockets and child programs, built on one system and run on each other
- [ ] 4.2 CI: build on each host, run on each target; x86_64 Linux on a real machine
- [ ] 4.3 Nazm's own programs cross-linked and run
- [ ] 4.4 Mutation entries

## 5. Closing
- [ ] 5.1 Archives carry the kits and the linker; sizes; licences, for the copyright holder
- [ ] 5.2 User documents, limitations, decisions log
