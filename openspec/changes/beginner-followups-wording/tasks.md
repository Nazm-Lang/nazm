## 1. The follow-ups

- [x] 1.1 F11: guide section "two names, one sequence"
- [x] 1.2 F12: a plain first sentence for `N0321` (the seed is exempted for diagnostic text, 2026-12-05)
- [x] 1.3 F13: `N0300` wording ("declared", "an `Int`"), both sides
- [x] 1.4 F14: the guide, the spec and `N0343` agree on the `_` match arm
- [x] 1.5 F15: `getting-started.md` leads with `brew` and the release archive

- [x] 1.6 F1: `=` and `=>` after a condition: a help line saying `==` or `>=` (and `<=` for `=<`)
- [x] 1.7 F2: a C-style `for (let …` or `for (i = …`: one diagnostic naming `for i in 0..6`, `for x in items` and `i += 1`
- [x] 1.8 F3: a keyword where a pattern is expected: a help line saying it is a keyword and cannot be a name
- [x] 1.9 F5: nothing reported after the first error of a C-style `for` or a keyword name, and no parse error reported at a token that follows bytes the lexer already refused

## 2. Evidence

- [x] 2.1 `docsdata.nz` regenerated; `cargo fmt --check`, `cargo lint`, `cargo xtask check`, the getting-started and docs tests pass
- [x] 2.2 The seed exemptions (`docs/internal/seed-freeze.txt`) and the decisions-log row; the front-end `syntax`, `render`, `check` and `diagids` comparisons agree
