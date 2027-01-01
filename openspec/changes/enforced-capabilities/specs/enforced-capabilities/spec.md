## ADDED Requirements

### Requirement: A sandboxed process is held to main's capabilities
A program built or run with `--sandbox` SHALL, before `main` starts, lose every authority over files, sockets and other
programs that `main`'s capabilities do not name, for its own code, C code and child processes
(`docs/user/spec.md`, *The capabilities*).

#### Scenario: C code without IoCap
- **WHEN** `main` takes `ForeignCap` and `OutCap`, and its C function opens a file
- **THEN** the system refuses the open, and the same program built without `--sandbox` opens it

#### Scenario: A child inherits the limits
- **WHEN** `main` takes `ProcessCap` and not `NetCap`, and the child opens a connection
- **THEN** the connection is refused

### Requirement: No partial sandbox
A program that cannot have all of its limits applied SHALL fail with `N0419` before `main` starts.

#### Scenario: A kernel without Landlock
- **WHEN** a sandboxed program starts on a Linux kernel without the required Landlock ABI
- **THEN** it writes `N0419`, runs nothing of `main`, and ends with status 2

### Requirement: Narrower grants only narrow
`--allow-read`, `--allow-write` and `--allow-port` SHALL only narrow what `main`'s capabilities allow.

#### Scenario: One folder
- **WHEN** a program is built with `--allow-read data` and reads a file outside `data`, directly or through a symlink
- **THEN** the read is refused

### Requirement: Nothing changes without the option
A program built without `--sandbox` SHALL be byte for byte what it was, apart from the runtime ABI revision.

#### Scenario: The corpus
- **WHEN** the corpus is built without the option before and after this change
- **THEN** every program's entry and runtime texts are the same
