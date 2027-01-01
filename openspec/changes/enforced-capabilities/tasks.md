## 1. macOS
- [x] 1.1 The `sandbox` unit, the entry's call, `main`'s capability set; `--sandbox` in `build` and `run`; `N0419`
- [x] 1.2 Attack tests from Nazm and from C, each also run without the option (`toolchain/commands/tests/sandbox.sh`, 35 of 35, 2027-01-01)
- [x] 1.3 The library under `--sandbox` with the capabilities it documents: name lookup, TLS (the right name, another name, nobody trusted; and a system that makes no policy, on which 0.13.2 crashes), and 54 calls of the modules that ask the system for something (`tests/sandbox-library`), the same with the option and without, on macOS and Linux, 2027-01-01. The other modules compute and ask for nothing
- [x] 1.4 The options shown in `--help`; the comparisons with the seed's text leave them out by name

## 2. Linux (aarch64, x86_64)
- [x] 2.1 Landlock and seccomp in the unit, both architectures' call numbers
- [x] 2.2 The same attacks in an aarch64 container, `io_uring`, `ptrace` and namespaces added; a kernel without Landlock is `N0419` (41 of 41, 2027-01-01; 77 with the narrower grants)
- [x] 2.3 x86_64 on a real kernel: `sandbox.sh` passes in CI's `host-safe` job (GitHub's x86_64 machine, Ubuntu 26.04, 2027-01-01). The x32
  calls have a case, `x32-call`, which a kernel without them skips
- [x] 2.4 `sandbox.sh` in CI on macOS and Linux (`xtask/tests/nazm_tools.rs`)

## 3. Narrower grants
- [x] 3.1 `--allow-read`, `--allow-write`, `--allow-port` on macOS and Linux (69 and 77 checks, 2027-01-01). Left open and said: on Linux a `listen` with no `bind` gets a port of the system's choice, which neither Landlock nor seccomp sees
- [x] 3.2 `--allow-run` on macOS and Linux (89 and 99 checks, 2027-01-01); refused on Windows, and on Linux beside an `IoCap` whose folders are not named. Linux: the loader must be let run, so the folders of programs are closed to children; `memfd_create` is refused

## 4. Windows
- [x] 4.1 A trial on two real PCs, 2027-01-01: AppContainer (`design.md`)
- [x] 4.2 The entry's second start, job object, attacks (`toolchain/commands/tests/sandbox-windows.sh`, 46 of 46 on Windows 10 and on Windows 11, 2027-01-01; in CI on Windows). Found there: Windows 10 refuses a container the `NUL` device the runtime holds a socket's descriptor by, so no connection was made; HTTPS, and its refusal of three bad certificates, done by hand on both

## 5. Closing
- [x] 5.1 Specification, guide (*A command runner the system holds to its word*, run by `sandbox.sh`), diagnostics, limitations, stability, capability matrix
- [ ] 5.2 Mutation entries for every clause and refused call (Windows: 11 of 11 caught; macOS and Linux: 34 tried, 31 caught and entered, 3 doubled by the system's own refusal: `TIOCSTI` on macOS, `ptrace` and the revision check on Linux; `--allow-run`: 8 of 8); the corpus unchanged without the option
- [ ] 5.3 Start-up cost in a quiet window; both code generators; the full gate
