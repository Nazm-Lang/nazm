# Design: enforced capabilities

## Measured first (2027-01-01, hand-written C)

| system | result |
| --- | --- |
| macOS 27, `(deny default)` | threads, entropy and inherited streams work; files, sockets, name lookup and `posix_spawn` refused. A child started under a profile that allows it inherits the limits (`cat /etc/hosts`: refused) |
| macOS start-up, 100 runs each, interleaved | 3.2 ms without, 10.1 ms with (medians; not a quiet window) |
| Linux 7.0 container, Landlock ABI 8 with seccomp | the granted directory reads, `/etc/passwd` refused, `socket` and `execve` refused; both work under Docker's own seccomp profile |
| Windows 10 and 11 | AppContainer (decision 5): about 40 ms more to start, by hand and not in a quiet window |

## Decisions

1. **Where.** A new runtime unit, `sandbox`, defines `nz.sandbox_enter`; the entry (`entry_ending`) calls it
   before anything else, `trace_init` included, so no task thread exists yet. Landlock and seccomp bind the
   calling thread and the threads it starts, which is enough only from there. A C library's constructors run
   before it: stated in the specification.
2. **What it is told.** The pipeline reads `main`'s capability types (it counts them today) into a set, with the
   paths and ports of SB3. They are constants in the executable, not environment variables: whoever starts the
   program cannot loosen it.
3. **macOS.** `(deny default)` and one clause per authority; no `mach-lookup` but the trust service's, in a program that
   reaches a TLS session: resolving a name needs none.
   Files are `file-read*` and `file-write*`, with `subpath` under SB3, the path canonicalised at start.
4. **Linux.** `PR_SET_NO_NEW_PRIVS`; Landlock on every program, `IoCap` included, because a Landlock domain also
   stops `ptrace` and `/proc/PID/mem` on processes outside it, and its scopes stop signals and abstract sockets
   leaving it; then seccomp. The filter checks the architecture first and refuses x32 calls. Always refused: `io_uring_*`
   (it opens sockets without `socket`), `ptrace` and its kin, mounts and namespaces, and typing into the terminal
   (`TIOCSTI`). Refused unless granted: `socket`; `execve` and a `clone` that is not a thread; and a file's mode, owner,
   times and attributes, which Landlock leaves alone. `clone3` answers `ENOSYS`, on which the C library uses `clone`.
   A local socket is refused even with `NetCap`, on macOS too: Docker's is every file on the machine.
   Landlock leaves `stat` alone as well, and so do we: a child cannot start without it.
   Least Landlock ABI: 6 (scopes). Below it: `N0419`.
5. **Windows.** A process cannot enter an AppContainer, so the entry starts its own executable again inside one,
   with the same arguments and streams, in a job object, and returns its status. Tried on two PCs (Windows 11,
   2027-01-01): with no capability the second start opened neither its own folder nor a connection, resolved no name
   and started no program; `internetClient` gave back connections and names, and leaving out the child-process policy
   gave back children; about 30 ms. It could read Windows' own files (`drivers\etc\hosts`), as every container can: a
   limit to state. A container opens only what an access list names it in, so the folders of SB3 get an entry for a
   container made for this run, removed after it. All of `IoCap` has no such form: on Windows a `main` that takes one
   must be given its folders, and a build without them is refused. A restricted token would open all files but cannot
   keep a program off the network, which is the half that matters more.
6. **Failure.** `N0419` is written to standard error and the status is 2, as other run-time failures. A refused
   action inside the program is the usual `IoError`, `PermissionDenied`.

7. **Found on the way: a certificate judged without its name.** With no policy from `SecPolicyCreateSSL`, the macOS
   verifier released a null and crashed; had it not, a trust made with no policy would have judged the chain and not
   whose it is. It now refuses. The toolchain's text only: the frozen seed's has the defect still.

## Attacks the tests must make

From Nazm and from C through `ForeignCap`, on each system: read and write outside; through a symlink out of a granted
folder; `..`; a hard link; a child program; a child that outlives its parent; TCP, UDP and a Unix socket; `io_uring`;
a 32-bit or x32 call; `ptrace` and `/proc/PID/mem` of another process; a signal to another process; a system service
(`open`, `launchctl`); an inherited descriptor; entering a second, looser sandbox; the limits applied from a task.
Each attack must **succeed** in the same program built without `--sandbox`, or the test proves nothing.

## Risks

- A system library that needs a service the profile refuses (TLS certificates, time zones, name lookup) fails in an
  odd way. Each std module's tests run sandboxed with the capabilities its documentation names.
- 7 ms at start-up on macOS. It is paid only with the option; reported in `performance.md`.
