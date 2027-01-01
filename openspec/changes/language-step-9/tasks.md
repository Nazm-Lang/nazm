# Tasks

## 1. Loop labels
- [x] 1.1 Parser, checker, lowering; `label` no longer reserved; semantic epoch 93
- [x] 1.2 `tests/language`: interpreted and by both backends; refusals; `nazm fmt`
- [x] 1.3 Five mutation entries, each applied by hand and caught, 2027-01-01
- [x] 1.4 Specification, grammar, limitations, stability
- [ ] 1.5 Editors: the tree-sitter grammar and the language server's rename of a label

## 2. Moving into a task
- [x] 2.1 `give` in `spawn`; refusals `N0640`, `N0641`
- [x] 2.2 `chan_give`, and channels of sequences
- [x] 2.3 The check when running (`N0421`), in the interpreter and both backends; the MIR validator and its mutant
- [x] 2.4 `tests/language` (`give`, `give-shared`, `give-tasks`, `give-refused`), nothing left allocated, and a thread sanitizer's run on macOS, 2027-01-01
- [x] 2.5 Nineteen mutation entries, each applied by hand and caught, 2027-01-01
- [ ] 2.6 The same under Linux and Windows

## 3. Trait objects
- [ ] 3.1 `dyn Trait` and `dyn Trait(v)`; 3.2 refusals; 3.3 the cost of a call and of making one, measured

## 4. Generic traits
- [ ] 4.1 Declarations, impls, lookup; 4.2 bounds; 4.3 persisted interfaces

## 5. Associated types
- [ ] 5.1 Declarations and impls; 5.2 `S.Item`; 5.3 `for` over a type with an impl
