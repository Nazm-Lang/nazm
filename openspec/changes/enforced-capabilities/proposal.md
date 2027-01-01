## Why

A Nazm program's `main` names the authority it takes, and the checker holds every function to it. Nothing
holds the **process** to it: a defect in the runtime, a C library called through `ForeignCap`, or a child
program reaches whatever the user can (`docs/user/limitations.md`; `docs/user/spec.md`, *The capabilities*).
Outside reviews of 2026-12 name this first among Nazm's gaps. The operating systems can enforce most of what
`main` already says, and the entry of a program is the toolchain's own text, so no seed change is needed.

## What Changes

- **SB1 — `--sandbox`** on `nazm build` and `nazm run`. Before `main`, the process gives up every authority
  that `main`'s capabilities do not name, for itself, its C code and its children, and it cannot take one back:

  | `main` takes | the process may |
  | --- | --- |
  | nothing, `OutCap`, `SpawnCap`, `TimeCap`, `RandomCap`, `VouchCap` | use the streams it was started with, compute, start threads |
  | `IoCap` | also read and write files |
  | `NetCap` | also open sockets and resolve names |
  | `ProcessCap` | also start programs, which are held to the same limits |
  | `ForeignCap` | nothing more: C has what the other capabilities give |

- **SB2 — refusal.** Where the system cannot apply the limits, the program does not start: a new failure,
  `N0419`, naming what is missing. There is no "best effort" form.
- **SB3 — narrower files, ports and programs**, given to the command and kept in the executable: `--allow-read DIR`,
  `--allow-write DIR`, `--allow-port PORT`, `--allow-run PROGRAM`. Each implies `--sandbox`; none grants what `main` does not take.
- **SB4 — a target that cannot** (WebAssembly, boards, mobile) or a library refuses `--sandbox` by name, and
  so does `nazm run --interpret`.

## What this does not promise

- **No limit to one host.** Landlock and Seatbelt limit ports, not host names or remote addresses. A host rule
  would be the library's check, not the system's, and is not part of this change.
- No limit on time, memory or processor use, and no defence against a defect in the system's kernel.
- A program built without `--sandbox` is unchanged, byte for byte.
- Seatbelt's `sandbox_init` with a written profile is an interface Apple marks deprecated. If a macOS release
  removes it, sandboxed programs there refuse to start (SB2); they never run unlimited.

## Impact

`docs/user/spec.md` (*The capabilities*, *Ending*), `guide.md`, `diagnostics.md`, `stability.md`,
`limitations.md`, `support.md`. Runtime ABI: the next free revision, taken at merge. Epoch: none, since no program
changes meaning without the option. Seed: none. Option surface: five options, **unstable** in 0.14.
