## ADDED Requirements

### Requirement: A workspace has one lockfile
A directory with `nazm-workspace.toml` SHALL be resolved as one build of all its members, recorded in one `nazm.lock` beside it
(`docs/user/spec.md`, *Workspaces*).

#### Scenario: A member by its own path
- **WHEN** a member is checked with `--locked` by its own directory
- **THEN** it is held to the workspace's lockfile

#### Scenario: A member outside the root
- **WHEN** a member's path, or what it links to, is outside the workspace
- **THEN** every command refuses the workspace with `N0515`

#### Scenario: No workspace
- **WHEN** a project has none of the new files
- **THEN** every command answers as before, byte for byte

### Requirement: An audit never passes unchecked
`nazm audit` SHALL exit 0 only when a valid and current database was matched against a lockfile that describes the project.

#### Scenario: A stale database
- **WHEN** the database was updated longer ago than `--max-age`
- **THEN** the command fails and says that nothing was checked

#### Scenario: A finding
- **WHEN** a locked version is in an advisory's range
- **THEN** the advisory is named and the status is 1

### Requirement: A project's trust is enforced
Where `nazm-trust.toml` stands beside the lockfile, a command SHALL take nothing from a registry whose state is not signed by a live
key that a trusted root key lists.

#### Scenario: A changed index
- **WHEN** an index file differs from the signed state
- **THEN** `lock`, `update`, `check`, `build` and `run` refuse it with `N0516`, with `--locked` and without

#### Scenario: An older registry
- **WHEN** the registry's state is older than the lockfile records
- **THEN** it is refused with `N0517`

### Requirement: A package runs nothing when it is built
Locking, checking, building, testing or publishing a package SHALL run no program or code that the package supplies, except its own
tests under `nazm test`.

#### Scenario: Files other tools would run
- **WHEN** a package holds scripts and manifests other tools would run
- **THEN** none has run after every command
