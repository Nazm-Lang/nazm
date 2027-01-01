## ADDED Requirements

### Requirement: One compiler driver, chosen one way
Every command that starts a C compiler driver SHALL start the one `NAZM_CLANG` names when it is set; else, on a Windows
host building for Windows, `libexec/nazm/cc/bin/clang.exe` where the stages are, when it is there; else `clang` on `PATH`.

#### Scenario: A Windows PC with no compiler
- **WHEN** the unpacked archive's `bin` and `System32` are all of `PATH`
- **THEN** `nazm build`, `nazm run`, `nazm test` and `nazm doctor` succeed

#### Scenario: Another clang on `PATH`
- **WHEN** a `clang` that does not work is on `PATH` before the archive's `bin`
- **THEN** it is not started

#### Scenario: A wrong `NAZM_CLANG`
- **WHEN** `NAZM_CLANG` is not an absolute path to a file
- **THEN** the command ends with status 4, names the variable and its value, and starts no other driver

#### Scenario: The archive's own is missing
- **WHEN** `libexec/nazm/cc` is not there and `NAZM_CLANG` is not set
- **THEN** `clang` on `PATH` is used, and without one the error says where the archive's own belongs

### Requirement: What was used is named
The object cache key, the provenance record and `nazm doctor` SHALL name a driver that is not `PATH`'s `clang`.

#### Scenario: Two drivers
- **WHEN** a program is built by one driver and then by another
- **THEN** the second build reuses none of the first's objects

### Requirement: Only listed files are bundled
`scripts/release-archive.sh` SHALL refuse a Windows archive without `--windows-cc`, and a file whose SHA-256 is not the
one in `scripts/windows-cc/FILES.txt`; it SHALL copy only the files listed there, with their licences, and the archive
SHALL be the same bytes for the same inputs. `scripts/verify-selfbuild.sh` SHALL refuse an archive whose
`libexec/nazm/cc` holds a file `SELFBUILD.txt` does not list, or one that differs.

#### Scenario: Another file
- **WHEN** the ZIP is not the pinned one
- **THEN** the script ends with status 2 and `refused [wrong-windows-cc]`
