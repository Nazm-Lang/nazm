## Why

`beginner-desk-study` (section 3) listed fifteen follow-ups, each its own change. This change takes five of
them, F11 to F15, the ones that are wording: a guide section, a diagnostic's first sentence, two words in
another, a documentation conflict and the order of the installation page. It changes no semantics.

## What Changes

- **F11, done.** `docs/user/guide.md` gets "Two names, one sequence" beside the type table, using program 21
  of the study (`let b = a;` on an `Ints`, ending with status 2), and says how it differs from a language
  that moves the value. No diagnostic.
- **F14, done.** The guide said an enum `match` has no `_` arm; the spec's *Enums* section said "no
  top-level wildcard"; `N0343`'s help offers `_`; the checker accepts it and warns (`N0632`). The guide and
  the spec's *Enums* now say what *Patterns* already says: `_` is accepted over an enum and is a warning,
  because it gives up being told when a variant is added. `N0343`'s help already agreed and is unchanged.
- **F15, done.** `docs/user/getting-started.md` section 1 leads with `brew install nazm-lang/tap/nazm` and
  the release archive (both from `README.md`) and keeps the source build as an alternative. The first
  program is unchanged.
- **F12 and F13, not done.** Both are the text of a diagnostic (`N0321`'s help; `N0300`'s "is written" and
  "a `Int`"). That text is in the frozen Rust seed (`crates/nazm-core/src/check/stmt.rs`) as well as in the
  Nazm-written checker (`compiler/sema.nz`), and `toolchain/frontend-tests/run.sh render` requires the two
  to print the same text, so changing one side breaks agreement and changing the other edits a frozen file
  (`docs/internal/seed-freeze.txt`). They stay open for a change that the copyright holder allows to
  touch the seed, or after the seed is retired.

## Capabilities

None added or changed.

## Impact

`docs/user/guide.md`, `docs/user/spec.md`, `docs/user/getting-started.md`, `toolchain/commands/docsdata.nz`
(regenerated), `openspec/changes/beginner-desk-study/tasks.md`. No compiler, runtime or seed file changes.
