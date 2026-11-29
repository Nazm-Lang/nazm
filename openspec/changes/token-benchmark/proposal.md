## Why

`docs/internal/research/evaluation.md` designs a comparison of what a coding agent spends in Nazm
against what it spends in languages it already knows: the arms, the metrics, the budget pinned in
dollars, tokens, turns and wall clock, repeated runs not treated as independent. It has no driver,
so nothing in it has ever been run. 0.12.0's proposal (`release-0-12-0`, item 4, decided 2026-11-28)
asks for the driver and a first run of the same tasks in Nazm, Python and TypeScript, reporting
tokens to a correct, tested solution and the failure modes.

The budget is decided: there is no paid API. Each task runs through Claude Code headless (`claude
-p`, JSON output) on the holder's Claude subscription. That subscription is shared with the holder's
working sessions and has usage limits, so the driver must pace itself to them, resume where it
stopped, and run only when no working session needs the allowance. The first run is a trial of five
tasks per language; the full run comes after. The report names the model and the Claude Code version
and says nothing about other vendors' models.

## What Changes

- **A driver**, `cargo xtask token-bench` (`xtask/src/tokenbench/`): `plan`, `validate`, `run`,
  `report`. It takes a task set (a prompt, a sandbox template and hidden cases per task) and an arms
  list; runs each (task, arm, repeat) in a fresh sandbox through `claude -p --output-format json`
  with a turn budget and a wall-clock timeout; judges the solution against the hidden cases outside
  the sandbox; and appends one JSON line per entry to `results.jsonl` (tokens in and out, cache
  tokens, turns, duration, verdict, model, Claude Code version).
- **Pacing.** A minimum gap between runs; a refusal to start while a Claude Code session in this
  account looks busy (`--no-idle-check` documents the off switch, because the check is a heuristic);
  on a rate or usage limit, a wait until the reset time the answer gave, else a fallback back-off,
  stopping cleanly with a resumable exit when the wait would pass a ceiling.
- **Resume.** An entry with a line in the journal is finished and skipped; a resumed run must be the
  run it resumes (same task-set digest, model, effort, budgets and Claude Code version).
- **A report** in the protocol's terms (`evaluation.md` §5): acceptance with the void count and rate
  beside tokens per accepted solution, the three cost lines apart, wall clock, turns, a per-task
  table, failure modes; any figure some runs did not report is a marked lower bound, never a zero.
- **The trial set**, `bench/token/trial/`: five tasks (sum, word frequencies, balanced brackets,
  run-length encoding, Roman numerals), each with a stub and hidden cases in Nazm, Python and
  TypeScript, and a reference solution per arm so the cases are checked against all three.
- **Not in this change:** the pre-registration (`evaluation-preregistration.md`, which binds the
  decision rule and is the holder's act), the decision rule's evaluation, the full 30-50 task set,
  the maintenance-task family, the holdout set, and the trial run itself.

## Capabilities

### New Capabilities
- `token-benchmark`: a paced, resumable driver that measures an agent's token cost per accepted
  solution through Claude Code headless, and a report that names its model and version.

## Impact

`xtask/` (a module, its dispatch and help), `xtask/tests/token_bench.rs`, `bench/token/trial/`,
`docs/internal/decisions-log.md`, `docs/internal/research/evaluation.md` is read and not changed.
Nothing the language means changes; the frozen seed's paths are untouched (`xtask/` is outside its
closure), so no exemption is needed.
