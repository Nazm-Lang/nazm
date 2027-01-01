# Packages: workspaces, advisories, signatures, a registry online

## Why
A Nazm project can depend on a path or on a local registry, and nothing more (fix plan, step 7; `docs/user/limitations.md`).
1. Several packages in one repository have a lockfile each, and no command acts on all of them.
2. Nothing says that a locked package has a known security defect.
3. A digest in an index says a copy is whole, not who published it: whoever can write the registry can change both.
4. There is no registry to fetch from.
5. The shipped `nazm check`, `build` and `run` refuse a registry dependency by name (status 6). Only the frozen Rust
   `nazm` carries it, so the registry cannot be used from a release at all.

## What changes
- **A. Workspaces.** `nazm-workspace.toml` lists members; one `nazm.lock`; `--member NAME` chooses.
- **B. `nazm audit`.** Reads a local advisory database and matches it against the lockfile.
- **C. Signatures.** A registry may be signed; a project that names its keys in `nazm-trust.toml` takes nothing unsigned.
  Registry dependencies are carried by the shipped `check`, `build` and `run`.
- **D. The registry online.** A protocol any HTTPS file host can serve, and its client. The client comes last.
- **E. No build scripts.** True today because there is no construct for one; held by a test from now on.

Authority: `docs/user/spec.md` (*Packages*, *Packages v2*), `docs/user/stability.md`, `docs/user/diagnostics.md` (`N0515` to
`N0517`), `docs/user/limitations.md`. New schemas: `nazm.workspace/1`, `nazm.trust/1`, `nazm.registry-keys/1`,
`nazm.registry/1`, `nazm.advisory-db/1`, `nazm.audit/1`, `nazm.lock/3` (signed registries only). No runtime ABI, no epoch.

## What does not change
`nazm.package/1`, `nazm.registry-index/1`, `nazm.lock/1` and `/2`, and every project that has none of the new files: the
same answers and the same bytes. The Rust seed.
