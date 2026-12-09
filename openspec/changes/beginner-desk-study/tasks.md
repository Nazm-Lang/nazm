## 1. The change

- [x] 1.1 This change: proposal, design, delta spec, tasks

## 2. The desk study

- [x] 2.1 Sources found, opened where possible and marked read, abstract or cited-from (study section 2)
- [x] 2.2 The per-aspect comparison of Python, JavaScript and TypeScript, Java, Go, Rust and Nazm (study section 3 and 7)
- [x] 2.3 Thirty-one mistake programs under `docs/internal/research/beginner-mistakes/`, each run, the exact output recorded
- [x] 2.4 Each diagnostic judged with the rubric (design.md section 3); verdict table (study section 6)
- [x] 2.5 The findings table: fifteen gaps and proposed changes (study section 8)
- [x] 2.6 The rubric in `docs/internal/decisions-log.md`

## 3. Follow-ups: each its own change and review (none is made here)

- [x] 3.1 F1: `=` for `==` and `=>` for `>=` after a condition (`N0100`): say what was meant (done in `beginner-followups-wording`)
- [x] 3.2 F2: a C-style `for`: name Nazm's `for` forms and `i += 1` (done in `beginner-followups-wording`)
- [x] 3.3 F3: a keyword used as a name: say it is a keyword (done in `beginner-followups-wording`)
- [x] 3.4 F4: an unclosed `{`: a label at the opening brace (done 2026-12-08, for a block the file ends inside; seed exempted by the holder 2026-12-05)
- [x] 3.5 F5: no misleading second `N0100` after a first parse or lexical error (done in `beginner-followups-wording`)
- [x] 3.6 F6: one help line each for `&`/`|` on `Bool`, `Str + Int`, a function used as a value, `Option` used as its inner type (done 2026-12-08, where an operator refuses them as `N0304`; seed exempted by the holder 2026-12-05)
- [x] 3.7 F7: nearest-name suggestion for an undefined name (done 2026-12-08 for an undefined variable, `N0200`, over the names in scope; a misspelt function in a call, `N0201`, is not done: it needs the built-in and imported function tables in both checkers)
- [x] 3.8 F8: index and length in the run-time index failure (done 2026-12-09: `this index is outside the sequence (index 2, length 2)`, in the same sentence on every path — both interpreters, the LLVM and Cranelift builds and the Nazm-written lowering and emitter; for a sequence, an array, a `Str`, `Bytes`, `Text`, the arguments and the environment; a range or a read or write of several bytes keeps its sentence; seed exempted by the holder 2026-12-05)
- [x] 3.9 F9: a type written in a call (done 2026-12-08, for a capitalised name followed by another value in an argument list; seed exempted by the holder 2026-12-05)
- [x] 3.10 F10: a warning for a discarded result of a pure call (done 2026-12-09, `N0639`, a warning, for a statement call of a `! {}` function or a read-only built-in with a value; seed exempted by the holder 2026-12-05)
- [x] 3.11 F11: guide section "two names, one sequence" (done in `beginner-followups-wording`)
- [x] 3.12 F12: a plain first sentence for `N0321` (done in `beginner-followups-wording`, seed exempted by the holder 2026-12-05)
- [x] 3.13 F13: `N0300` wording ("declared", "an `Int`") (done in `beginner-followups-wording`, seed exempted by the holder 2026-12-05)
- [x] 3.14 F14: reconcile the guide, the spec and `N0343` on the `_` match arm (documentation) (done in `beginner-followups-wording`)
- [x] 3.15 F15: `getting-started.md` leads with `brew` and the release archive (done in `beginner-followups-wording`)

## 4. Not done, and whose

- [ ] 4.1 A second rater, preferably not a Nazm developer, re-judging the 31 verdicts
- [ ] 4.2 A re-run of the 31 programs against the 0.12.0 binary before any follow-up merges
- [ ] 4.3 Whether to study real beginners at all (the holder's decision; this study is a desk study by decision)
- [ ] 4.4 Opening the sources marked abstract or cited-from (Becker et al. 2019 in full, Denny et al. 2014, Qian and Lehman 2017, Sorva 2013, the concurrency studies)
