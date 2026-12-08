## Why

`beginner-desk-study` (section 3) listed fifteen follow-ups, each its own change. This change takes eleven of
them: F11 to F15, the ones that are wording (a guide section, a diagnostic's first sentence, two words in
another, a documentation conflict and the order of the installation page), and F1, F2, F3 and F5, which are
the text of parse diagnostics and the suppression of a cascading second one. It changes no semantics: no
program is accepted or refused that was not, and no diagnostic code changes.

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
- **F12 and F13, done (the holder's decision, 2026-12-05).** The text is in the frozen Rust seed as well as in
  the Nazm-written checker, and `toolchain/frontend-tests/run.sh render` requires the two to print the same
  words, so both sides change together; the holder allowed seed exemptions for diagnostic text only.
  `N0321`'s help (the spawn site) now begins "a task cannot be given this, because the task and the code that
  started it could both change it at the same time." and keeps the rest. `N0300`: "`n` is written `Int`"
  becomes "`n` is declared `Int`", and "must produce a `Int`" becomes "must produce an `Int`" (a function and a
  closure; a type name starting with `A`, `E`, `I` or `O` takes "an").
- **F1, done.** In the block a condition leads to, when the token found is `=` the help says "`=` assigns; to
  compare two values, write `==`"; for `=<` (`=` and `<` touching) "there is no `=<`; write `<=` ..."; for `=>`
  "there is no `=>` comparison; write `>=` ...". The message and label are the old ones.
- **F2, done.** `for (let ...` and `for (NAME = ...` (never a tuple pattern) give one `N0100`: "a `for` loop is
  written `for NAME in ..., not with a counter, a test and a step`", with the help naming `for i in 0..6 { ... }`,
  `for x in items { ... }` and `while` with `i += 1` (there is no `i++`).
- **F3, done.** A keyword where a pattern is expected keeps "expected a pattern, found `match`" and its help
  becomes "`match` is a keyword and cannot be a name; choose another name". The keywords are the twenty the
  lexer reserves (`fn` to `impl`).
- **F5, done, in two parts, diagnostics only (the tree is unchanged).** After the C-style `for` and the keyword
  help the rest of the item's diagnostics are withheld, as they already are when an item's delimiters do not
  balance (what follows is that grammar read as another). And a parse error is not reported at a token that
  follows bytes the lexer refused (a string with no closing quote, a character no token starts with): the
  lexer already said what is wrong, and the parser's report is that mistake seen from the next token.
  Decision recorded in `docs/internal/decisions-log.md`.

## Capabilities

None added or changed.

## Impact

`docs/user/guide.md`, `docs/user/spec.md`, `docs/user/getting-started.md`, `toolchain/commands/docsdata.nz`
(regenerated), `openspec/changes/beginner-desk-study/tasks.md`, the study's program records. For F1, F2, F3, F5, F12
and F13: `crates/nazm-syntax/src/parser.rs` and `crates/nazm-core/src/check/{mod,function,call,stmt}.rs` (the
seed, exempted), `compiler/{syntax,sema,analyse}.nz`, and `toolchain/frontend-tests/run.sh` (an apostrophe in a
comment ended its quoted `sh -c` script early; the script did not parse).
