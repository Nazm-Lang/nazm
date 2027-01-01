# Design: release trust

## D1. The rebuild
1. **What is compared.** All nine programs of the self-build, by the digests in the archive's `SELFBUILD.txt`; the four
   that ship, against the archive's own files; and the documents, against the source. The three lists of programs (the
   release's, the source's, the rebuild's) must be one. `INSTALL.txt` and `SELFBUILD.txt` are written when the archive
   is packed, on a Mac, so they are named as not compared.
2. **From what.** A clean checkout at the release's `source-commit`, with its `build-input-digest`. That commit can be
   older than the tag (0.13.2: `4aaa1029`, then the notes), so the archive names it and the workflow checks that the tag
   contains it. The scripts come from the workflow's own checkout, so an old release can be built again too.
3. **Fails closed.** Missing, extra or different is status 1; a dirty or wrong source, a rebuild that is not whole, or
   one that compared nothing is status 2. Only `identical` is 0. What the two machines' tools were is printed beside it
   and decides nothing.
4. **Which targets.**

| target | compared | why |
| --- | --- | --- |
| `aarch64-unknown-linux-gnu` | yes | The whole self-build, natively on GitHub's arm runner, in the repository's image |
| `x86_64-unknown-linux-gnu` | yes | Its bytes are made on aarch64 by that stage 3 (phase 1 of `linux-x86-selfbuild.sh`). Emulation runs the programs in phase 2 and makes none of them, so it is not repeated |
| `aarch64-apple-darwin`, `x86_64-apple-darwin` | no | Apple's clang and SDK write the code and are not pinned: 0.13.2 had clang 2100.3.34.2 and SDK 27.3, and a runner has its own Xcode. A difference would say nothing. Its Apple Silicon runner can hold no container (no nested virtualisation [1]) and 7 GB of memory [1] |
| `x86_64-pc-windows-gnu` | no | Its builder is a macOS stage 3, and it is linked by Homebrew's MinGW-w64 (gcc 16.2.0 for 0.13.2), which moves |

5. **Does it fit?** By the documents, for memory and time limits; it has not run. The runner has 4 CPUs, 16 GB of memory
   and 14 GB of disk [1]; a job may take 6 hours [2]. The container takes 4 GB and one CPU. Two deadlines of three hours
   each and the image do not fit in six hours if both are used up; the self-build takes about one on the maintainer's
   Mac (`xtask/src/commands/contained.rs`). If it runs out, the x86_64 half becomes a second job.
6. **Disk.** The image is about 9 GB, its cache volume 6 more, and the run may write 8: more than 14. The job removes
   the runner's Android, .NET and other toolchains first and stops if 34 GB are not free. It lowers no limit.
7. **The storage limit.** `--storage-opt size` needs XFS with `pquota` under overlay2 [3]; the runner's disk is ext4. The
   job gives Docker an XFS volume in a file, then tries the limit, which `contained probe` does not, and runs the probe.
   Dropping the option would have been simpler and would have weakened containment.
8. **The image is not pinned to the byte.** The Dockerfile names `rust:1.98.1-slim-trixie` and Debian's packages by
   name. A later Debian libc or clang can change the programs, and then the comparison is red though nobody cheated;
   0.13.2's two images already had `deb13u4` and `deb13u5` of glibc. The log names the difference. Pinning the base by
   digest and the packages by `snapshot.debian.org` is the cure; it changes every contained run, so it is a task.

## D2. The statement
- **Form.** An in-toto Statement v1 with the SLSA provenance v1 predicate [4]: one subject, the archive, by SHA-256.
- **Made from the archive only.** Commit, target, version, configuration and tools; as inputs the source, the seed, and
  for a cross-built target its builder; as by-products the digests of the self-build's own records. So the check makes it
  again and compares bytes: there is no second description to keep true. The embedded builder's record is held to the
  digest the self-build gave it. Files that were copied in and not built (`bundled` lines, `windows-linker`) are named
  with their source, or there is no statement.
- **Who vouches.** The statement is not signed by itself. It is listed in `SHA256SUMS`, and the holder signs that.
- **Not claimed: any SLSA level.** Level 2 needs a hosted build platform and provenance that platform signs [5]; a
  release is built on the maintainer's machine, and the maintainer writes and signs what is said. Level 1 asks for no
  more than what a release would then carry, but none has been published with it. The rebuild is a comparison, and
  raises no level.
- **Not the same as `nazm attest`.** That signs a user's own build with an OpenSSH key and BLAKE3 digests.

## D3. The order of trust
The signer, named by the reader; the signature over `SHA256SUMS`; every file by its digest, none unlisted; each archive's
statement. `DIR/SIGNER` is what the signing recorded, useful to the holder and proof of nothing. `index.json` and
`sbom.json` are published beside the archives and are not in `SHA256SUMS`: the script says they were not checked.
Without cosign the last two steps still run, the script says that the signature was not looked at, and it fails.

## An option, off: GitHub's own attestation of the rebuild
`actions/attest` [6] could sign the comparison with the workflow's identity, so a reader need not trust the log of a run.
It would be one more step after `compare`, `actions/attest@1e69f48acb82d1966a394da916b4c1698aa569d6` (v4.2.2), with the
archive as `subject-path` and the result, made JSON, as `predicate-path`; the job would need `id-token: write` and
`attestations: write`. Checked with `gh attestation verify ARCHIVE -R Nazm-Lang/nazm --predicate-type URI`. For a public
repository the bundle also goes to a public log that cannot be changed [7]. That is publishing, so it is the copyright
holder's decision. It says which workflow compared what, not that the release is safe.

## Sources
Read 2027-01-01. [1] <https://docs.github.com/en/actions/reference/runners/github-hosted-runners>
[2] <https://docs.github.com/en/actions/reference/limits>
[3] <https://docs.docker.com/reference/cli/docker/container/run/>
[4] <https://slsa.dev/spec/v1.2/build-provenance>
[5] <https://slsa.dev/spec/v1.2/build-requirements> [6] <https://github.com/actions/attest>
[7] <https://docs.github.com/en/actions/concepts/security/artifact-attestations>
