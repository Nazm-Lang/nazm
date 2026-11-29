## 1. The change

- [x] 1.1 This change: proposal, design, tasks, spec (shaped like `linux-toolchain`)

## 2. The driver

- [x] 2.1 `xtask/src/tokenbench/`: the task set reader, the `claude -p` call and its answer's classification, the hidden test, pacing, the journal, the report, `cargo xtask token-bench plan|validate|run|report`
- [x] 2.2 One call per sandbox from a fresh template, the prompt on standard input, `NAZM_*` removed from the environment, the process runner of `procs.rs` for every child
- [x] 2.3 Budgets (turns, wall clock) and their outcomes; missing usage void, never zero
- [x] 2.4 Pacing: the minimum gap, the idle check (a heuristic, with `--no-idle-check`), limit waits to the reset time with a fallback and a ceiling, exit statuses 3 and 4
- [x] 2.5 Resume by journal; refusal of a resume under a different task set, model, effort, budgets or Claude Code version
- [x] 2.6 The report

## 3. The trial set

- [x] 3.1 `bench/token/trial/`: five tasks, hidden cases (10 to 12 each), a stub and a reference solution in Nazm, Python and TypeScript; `validate` passes 15 of 15 (Python 3.15.2, Node 24.13.0, `nazm` 0.10.0 here)
- [x] 3.2 Comparability written down (design.md)

## 4. Tests

- [x] 4.1 `xtask/tests/token_bench.rs` against a fake `claude`: accepted, wrong, missing solution, resume, a changed configuration, a limit with and without a reset time, a wait past the ceiling, retry then void, usage missing, both turn-budget paths, the wall-clock kill, a busy session, waiting for idle, the minimum gap, the report's contents (model, version, lower bounds, no other vendor named), `plan`, `validate` (all verdict classes), only the solution file judged, and the committed trial set
- [x] 4.2 `cargo xtask check` and clippy green

## 5. Not done, and whose

- [ ] 5.1 The trial run (pins decided (the copyright holder, 2026-11-29: "continue next with your recommendations"): `--model claude-sonnet-5-5 --effort medium`, the Nazm arm keeps `docs/user/guide.md`, run only while the holder is away, with the idle check on; whether the full run needs a separate OS user is decided before 5.3): 5 tasks x 3 arms, `--limit 1` first (the holder reads the first record, which is also the real check of the flags). The holder starts it, in a window when no working session needs the allowance
- [ ] 5.2 The pre-registration (`evaluation-preregistration.md`): the holder's act; it binds the decision rule
- [ ] 5.3 The full set: 30-50 tasks, the maintenance family, a holdout kept outside the agent's reach; powered from the trial's variance
- [ ] 5.4 A port of the driver to Nazm, once the trial has shown its shape is right
