## ADDED Requirements

### Requirement: A release is verified from a signer the reader names
`scripts/verify-release.sh` SHALL take the signer from its caller and never from the download, and SHALL succeed only when
the signature, the digest of every file present and each archive's provenance statement hold (`SECURITY.md`).

#### Scenario: A changed download
- **WHEN** an archive or a statement is changed, a file is not listed, or the signature is missing or another's
- **THEN** it is refused, with a message that names the file or the signer, and a status that is not 0

#### Scenario: No cosign
- **WHEN** cosign is not installed
- **THEN** what was checked and what was not is said, and the status is not 0

### Requirement: Each archive has a provenance statement
`scripts/release-archive.sh` SHALL write for each archive an in-toto statement made from the archive's own record, and
list it in `SHA256SUMS`. `scripts/sign-release.sh` SHALL NOT sign an archive without it.

#### Scenario: A statement about something else
- **WHEN** the statement is another archive's, or says what the archive's record does not
- **THEN** it is refused, signed or not

### Requirement: A rebuild is compared byte for byte
`scripts/rebuild-compare.sh compare` SHALL succeed only when every program of the self-build and every compared file of the
archive is on both sides with the same bytes, built from the clean source the release names.

#### Scenario: Nothing to compare
- **WHEN** the rebuild holds no program
- **THEN** it is refused, and never a pass

#### Scenario: A target that cannot be compared
- **WHEN** the target is macOS or Windows
- **THEN** it is refused, with the reason
