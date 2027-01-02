# Tasks

## 1. Loop labels
- [x] 1.1 Parser, checker, lowering; `label` no longer reserved; semantic epoch 93
- [x] 1.2 `tests/language`: interpreted and by both backends; refusals; `nazm fmt`
- [x] 1.3 Five mutation entries, each applied by hand and caught, 2027-01-01
- [x] 1.4 Specification, grammar, limitations, stability
- [x] 1.5 Editors: a label is a local to the language server and `nazm patch`: found, renamed and coloured, from its loop
  and from each `break` and `continue` (2027-01-01). No tree-sitter grammar exists yet (`Nazm-Lang/tree-sitter-nazm` is a plan),
  so there is none to change

## 2. Moving into a task
- [x] 2.1 `give` in `spawn`; refusals `N0640`, `N0641`
- [x] 2.2 `chan_give`, and channels of sequences
- [x] 2.3 The check when running (`N0421`), in the interpreter and both backends; the MIR validator and its mutant
- [x] 2.4 `tests/language` (`give`, `give-shared`, `give-tasks`, `give-refused`), nothing left allocated, and a thread sanitizer's run on macOS, 2027-01-01
- [x] 2.5 Nineteen mutation entries, each applied by hand and caught, 2027-01-01
- [x] 2.6 The same under Linux and Windows: CI on Linux (`the_language_the_seed_does_not_have`), and on a
  Windows PC all 33 cases with each backend, 2027-01-02

## 3. Trait objects
- [x] 3.1 `dyn Trait` and `dyn Trait(v)`, in the interpreter and both backends, across modules, in generic functions
- [x] 3.2 Refusals `N0642`, `N0643`, and `N0616` for an object that could own itself
- [x] 3.3 Cost counted: a closure a method to make one, nothing to call one (`design.md`, D5)
- [x] 3.4 `tests/language` (`dyn`, `dyn-ends`, `dyn-flow`, `dyn-generic`, `dyn-modules`, `dyn-names`, `dyn-refused`, `dyn-unseen`), nothing left allocated, 2027-01-01
- [x] 3.5 Eighteen mutation entries, each applied by hand and caught, 2027-01-01
- [x] 3.6a The same under Linux and Windows, as 2.6. No tree-sitter grammar exists (1.5)
- [x] 3.6b Time of a call and of making one, measured (2027-01-02, `docs/internal/performance-log.md`)

## 4. Generic traits
- [x] 4.1 Declarations, impls, lookup, in the interpreter and both backends
- [x] 4.2 Bounds, trait objects, provenance
- [x] 4.3 Persisted interfaces
- [x] 4.4 `tests/language` (`trait-generic`, `trait-modules`, `trait-names`, `trait-flow`, `trait-refused`, `trait-interface`),
  nothing left allocated, 2027-01-01
- [x] 4.5 Seventeen mutation entries, each applied by hand and caught, 2027-01-01
- [x] 4.6 The same under Linux and Windows, as 2.6

## 5. Associated types
- [x] 5.1 Declarations and impls, those of generic types included; `N0642` for `dyn`
- [x] 5.2 `S.Item` and `Self.Item`, in functions, impls and default bodies, in the interpreter and both backends
- [x] 5.3 `for` over a type with `@std/iter`'s `Source`
- [x] 5.4 `tests/language` (`assoc`, `assoc-modules`, `assoc-flow`, `assoc-memory`, `assoc-refused`, `assoc-interface`), nothing left allocated,
  2027-01-01
- [x] 5.5 Fifteen mutation entries, each applied by hand and caught, 2027-01-02
- [x] 5.6 The same under Linux and Windows, as 2.6
- [x] 5.7 What an associated type must have, `[S: Source, S.Item: Show]`, in functions and impls; `source_collect`, `source_take` and `source_zip` in `@std/iter`;
  `tests/language` (`assoc-requires`, `assoc-requires-refused`, `assoc-interface`); six mutation entries, each applied by hand and caught, 2027-01-02
