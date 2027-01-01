## 1. One choice
- [x] 1.1 `cc.nz`; `build`, `run`, `test`, `runtime build`, `accel` and `doctor` go through it
- [x] 1.2 The object cache key and the provenance record name it
- [x] 1.3 `nazm test` finds itself with `System32` alone on `PATH` (`powershell.exe` is not in that folder)

## 2. The archive
- [x] 2.1 The list, its pinned digest, the copier and the licence texts (`scripts/windows-cc/`)
- [x] 2.2 `release-archive.sh --windows-cc`, `verify-selfbuild.sh`, and their test
- [ ] 2.3 A real archive, from a self-build of a clean commit
- [ ] 2.4 The release workflow or runbook of the next release gives `--windows-cc`

## 3. Tests
- [x] 3.1 `bundled-windows.ps1`: 30 of 30 on Windows 10 (`win4`) and on Windows 11 (`win2`), 2027-01-01, with Nazm's programs cross-built from this tree; paths and file names in Latin, Bengali and Japanese letters and an emoji among them. There is no DLL to test: `--shared` is refused for Windows, and the test holds that
- [x] 3.2 `named-clang.sh`: 26 of 26 on macOS, 2027-01-01; in CI on macOS and Linux (`xtask/tests/nazm_tools.rs`)
- [x] 3.3 Seven mutants, each caught by hand. Two more for paths (`windows-paths-by-code-page`, `own-path-by-code-page`): the faults were seen failing the test before each fix, not applied as written
- [ ] 3.4 `bundled-windows.ps1` in CI: a Windows job needs the pinned llvm-mingw first. Until then it is run on the archive before a release, as `installed-windows.ps1` is

## 4. Closing
- [x] 4.1 README, getting started, support, limitations, licensing
- [x] 4.2 The runtime opens files by wide names on Windows (`windows_paths`, `toolchain/pipeline/rtgen.nz`), and `bundled-windows.ps1` counts that case
- [ ] 4.3 The licence points of D4, for the copyright holder
