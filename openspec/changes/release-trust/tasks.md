# Tasks

- [x] 1.1 `scripts/rebuild-compare.sh`: fetch, commit, build, compare
- [x] 1.2 `.github/workflows/rebuild.yml`, started by hand, read-only permissions, actions pinned by commit
- [x] 1.3 The first run, on the published 0.13.2, 2027-01-01 (run 53148117385): `identical`, 9 programs and the archive's
  files, for both Linux architectures:
  `gh workflow run rebuild.yml -R Nazm-Lang/nazm -f release=v0.13.2 -f commit=4aaa10293fb845125de842ec093f7d703f2c79f9`
- [x] 1.4 Not needed: 1.3 shows no difference. The image pinned to the byte (design D1.8) is for when one comes from Debian's
  packages
- [x] 2.1 `scripts/release-provenance.py`; `release-archive.sh` writes and lists the statement, `sign-release.sh` needs it.
  Tried on the five published 0.13.2 archives: each gives a statement, and the builders' records have the digests named
- [x] 3.1 `scripts/verify-release.sh`, link by link
- [x] 4.1 Tests: `toolchain/selfbuild/tests/release-trust.sh`, 32 cases, run by `xtask/tests/release.rs` on macOS and Linux
- [x] 4.2 Mutation entries: 24, each applied by hand and caught (2027-01-01)
- [x] 5.1 Bootstrap, limitations, getting started, `SECURITY.md`, the runbook of a release
- [ ] 6.1 The holder: whether the next release is signed, and the identity and issuer to publish in `SECURITY.md`
- [ ] 6.2 The holder: whether the rebuild is attested in the public log (design, *An option, off*)
- [ ] 6.3 After a signed release: the real cosign on it, `scripts/verify-release.sh DIR IDENTITY ISSUER`
- [x] 6.4 After 1.3 is green for a release: say so in `docs/user/limitations.md`
