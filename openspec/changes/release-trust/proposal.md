# Release trust

## Why
A release is built on one machine, and a reader has to believe that machine (fix plan, step 6).
1. Nobody else has built a release again. The self-build shows that the toolchain reproduces itself on the
   maintainer's Mac; `docs/user/limitations.md` says that no other machine has shown it.
2. The archive says how it was built in `SELFBUILD.txt`, in words and lines of our own. No tool reads it.
3. `scripts/verify-release.sh` took the signer's name from the downloaded directory when none was given, so a
   changed download could name its own signer. A file nobody listed was passed over.

## What changes
- **D1. A rebuild on a second machine.** `scripts/rebuild-compare.sh` builds the programs of a release again, from
  the commit it names, and compares every byte. `.github/workflows/rebuild.yml`, started by hand, runs it on a
  GitHub arm machine, for both Linux targets.
- **D2. Provenance.** `nazm-TRIPLE.tar.gz.intoto.json`: an in-toto statement for each archive, made from the record
  the archive carries, and covered by the signed `SHA256SUMS`.
- **D3. `verify-release.sh`** goes link by link, from the named signer down, and refuses at each.

## What does not change
The signature stays Sigstore's keyless one over `SHA256SUMS`, made by the copyright holder alone (decided 2026-10-15).
No program, limit or container changes, and the seed is not touched. No SLSA level is claimed.
