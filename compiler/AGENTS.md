# compiler/ — the front end written in Nazm

Specialises the root `AGENTS.md` for this subtree; it relaxes nothing there.

- **What is here.** The lexer, parser, checker facts and diagnostics of the toolchain's front end
  (`diagnose.nz` is the program the toolchain builds as `fe`), the conformance corpus, and the
  drivers `lexer.nz` and `parser.nz`. The first-generation compiler (`analyse.nz`, `emit.nz`,
  `module.nz`, `check.nz`) and `bootstrap.sh` were removed in December 2026
  (`docs/internal/bootstrap.md`, section 5); do not look for them.
- **Nothing here runs on the host as a stage without a ceiling.** The generated stages `nzlex` and
  `nzparse` and the selfhost suite run only through `cargo xtask contained selfhost`; the self-build
  runs through `cargo xtask contained selfbuild` or the macOS `host-run` legs
  (`docs/internal/runbook.md`, *Mandatory containment*). The stage builders refuse to start
  uncontained; never work around that.
- **The lexer and parser are held to the seed's.** `crates/nazm-cli/tests/selfhost.rs` compares
  `lexer.nz`'s tokens and `parser.nz`'s trees with the Rust lexer's and parser's on every source in
  the tree. A construct the Nazm parser does not handle is refused by name, never skipped.
- `conformance/` is a corpus with expected outputs (`toolchain/commands/tests/conformance.sh` runs it,
  with the parity probes in `toolchain/conformance/parity/`); a case is changed only with the rule it tests.
- Layout: `nazm fmt --check compiler/*.nz`.
