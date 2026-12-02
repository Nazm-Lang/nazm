## Why

`release-0-12-0` item 3.3 (decided by the copyright holder, 2026-11-28) asks for a beginner study before
Nazm's diagnostics and guide are changed for beginners: published research and public learner posts,
compared across languages, and then Nazm checked against what they found. The holder decided it is a
**desk study only**: no recruiting, no surveys, no contacting anyone, and nothing may claim Nazm was
tested on beginners. This change is its first slice: the method, the study, the check of Nazm against it,
and the list of changes it proposes. It makes none of those changes.

## What Changes

- **A method** (`design.md`): the sources and the rules for including them, how a diagnostic is judged
  actionable (a four-question rubric), and the threats to validity.
- **The study** (`docs/internal/research/beginner-desk-study.md`): sources with a read, abstract or
  cited-from mark on each; per aspect (syntax, error messages, installing and the first program, the
  commonest mistakes, the hard ideas) what the evidence says and how Python, JavaScript and TypeScript,
  Java, Go, Rust and Nazm compare.
- **Thirty-one programs** (`docs/internal/research/beginner-mistakes/`), one beginner mistake each, taken
  from Blackbox's eighteen Java mistakes and the error-message and hard-idea literature, run through
  `nazm check` and `nazm run`, each diagnostic recorded exactly and judged.
- **A findings table**: fifteen gaps, each with a proposed diagnostic or guide change. They are
  follow-ups (`tasks.md` section 3), each to be its own change and review.
- **Not in this change:** any change to a diagnostic, the guide, the spec or the compiler; any contact
  with a beginner; a second rater; a re-run against a newer binary; the 0.12.0 beginner work itself.

## Capabilities

### New Capabilities
- `beginner-study`: the rules a beginner study of Nazm follows so that its evidence is never overstated.

## Impact

`docs/internal/research/` (the study and the programs), `docs/internal/decisions-log.md` (one row, the
rubric), this change. Nothing the language means changes; no embedded documentation is touched, so
`toolchain/commands/docsdata.nz` is not regenerated.
