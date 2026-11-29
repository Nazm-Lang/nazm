## Context

`docs/internal/research/evaluation.md` is the protocol: arms, metrics, a budget pinned in four ways,
arms interleaved, task identity as a random effect, hidden acceptance tests outside the agent's
writable environment, missing cost data never silently zero, and a decision rule that is not binding
until pre-registered. This change builds the instrument for the first measurement. It decides
nothing the protocol leaves to the holder.

## Where it lives, and why not in Nazm

The project's direction is tooling in Nazm where practical, and the harness is being ported
(`toolchain/harness/`). This driver is in Rust, in `xtask`, for three reasons that hold today:

1. **It must run on the host.** It starts the holder's logged-in `claude` and spends the holder's
   subscription. The Nazm harness programs run contained (no network, a Linux container that cannot
   mount `/Volumes/Dev`) or under `host-run` with a 2 GiB heap ceiling for stages that build the
   compiler; neither is a place for a long-lived process that waits hours for a usage limit.
2. **It needs the process runner `xtask` already has.** `xtask/src/procs.rs` runs a child in its own
   process group, ends its whole tree at a deadline, and has a watchdog for the case that this
   process dies. The driver reuses it unchanged for `claude` and for every hidden-test run; a second
   implementation is what `procs.rs` says it exists to prevent.
3. **The seed is frozen.** A new crate would change `Cargo.toml` and `Cargo.lock`, both seed paths,
   and need a holder-edited exemption. `xtask/` is outside the seed's closure; the module adds no
   dependency.

`crates/nazm-agent-bench` (N35) was read and not reused. It puts single requests, with no tools and
no conversation, to a provider's API under a dollar cap and a dated price list. This benchmark runs
an agent loop with tools in a sandbox on a subscription, where there are no dollars to cap and the
unit is the whole run. They share only the idea of a journal. It is not in the seed's closure
(`cargo tree -p nazm-cli` does not reach it, though the 2026-11-09 exemption names its `suite.rs`), so
freezing was not the reason; a new crate would be (next section).

A port to Nazm is a later task (tasks.md, 5.4), worth doing once the trial has shown the driver's
shape is right; the task set, the journal and the report are data and move unchanged.

## The task set and how comparability is kept

Layout: `arms.toml`; `tasks/ID/prompt.md`, `tasks/ID/template/ARM/…`, `tasks/ID/hidden/N.in|out`;
`reference/ARM/ID.EXT`. Each task is a program that reads standard input and writes standard output,
judged on a hidden case list. That is the one interface all three languages share, so nothing in a
task favours a standard library.

Comparability, in the protocol's terms (§4):

- **One prompt.** Each task has a single `prompt.md`; the driver fills in only `{language}`, `{file}`
  and `{run}` per arm, plus an arm's own `note`. The example in the prompt is the same text.
- **One interface, one size.** Five small tasks, each solvable in 10 to 40 lines in any of the three
  languages. A reference solution exists in every arm and every one passes the hidden cases
  (`validate`), so a case that only one language could pass is found before any run.
- **Equal starting point.** Each arm's stub is the same thing in its language: a file that reads all
  of standard input into a variable and does nothing else (Nazm's carries `main`'s capability
  parameters, because they are how a Nazm program reads input).
- **Equal budgets.** The same turn budget and wall-clock timeout for every arm, and the same model,
  effort and tool access; they are written to `run.json` and a resume must match.
- **Arms differ only where the protocol allows.** The language, its tools (`check`, `run`) and, for
  Nazm, a context file: Nazm is not in a model's training data as Python and TypeScript are, so its
  arm is given the published guide (`docs/user/guide.md`, ~75 KB) in the sandbox, and the tokens
  spent reading it are counted. This is the arm's honest cost, not a hidden advantage; it is the
  first thing the holder may want to change (a shorter guide, or none).
- **Interleaved.** Within a repeat block each task runs in every arm, and the arms' order rotates from
  task to task, so a slow hour or a tightening limit does not land on one arm.

The trial set is a *development* set in the protocol's sense (§3): it lives in the repository the agent
can in principle find on disk. The full run's holdout must not (the protocol says where it lives);
this change does not provide one.

What the trial set does not contain: backend-service tasks, the feature-change-in-an-existing-service
family, concurrency or persistence. Those are the full set's.

## Isolation and permissions

Each call starts in a fresh directory made from the template (and again for a retry, since a limit or
failure may have left edits). The safest settings that still let an agent write and test a program:

- `--safe-mode --restricted --strict-mcp-config --disable-slash-commands`: no user or project
  configuration, `CLAUDE.md`, hooks, plugins, skills or MCP servers reach the run, so every arm
  starts from the same bare agent and the holder's private instructions are not in the prompt; the
  file tools are confined to the working directory.
- `--tools Bash,Read,Write,Edit,Glob,Grep` with `--allowedTools` naming the file tools and
  `Bash(PATTERN)` for only the arm's own command, `--permission-mode dontAsk` and
  `--permission-prompts none`: anything not allowed is denied at once and nobody is asked.
- `--disallowedTools WebFetch,WebSearch`.
- `--no-session-persistence`: nothing is written into the holder's session history (the idle check
  reads it) and nothing can be resumed across runs.
- The prompt goes in on standard input, because `--tools` and `--allowedTools` take lists and would
  swallow a trailing argument.
- Every `NAZM_*` variable is removed from the environment of the agent and of the hidden test (a
  developer's checkout sets some, and `NAZM_RESULT_REPORT` makes `nazm run` print an extra line); a
  user's `nazm` is run without them, so the benchmark's is too.

Known limits, stated rather than implied away. `Bash(python3 *)` allows `python3 -c`, which can do
anything the account can; the allow list narrows what the agent is *offered*, not what a determined
program could do. A hard guarantee needs a separate OS user or a container, which the holder may
choose for the full run. The hidden cases are outside the sandbox but on the same disk.

The hidden test copies only the arm's one file into a fresh directory and runs it there, so an agent
that leaves a helper, edits tooling or tampers with other files cannot change what is judged. A
program that cannot be started at all (the language's tool is missing) is a void entry, the
evaluator's fault, not a failure of the agent.

## Pacing

- **Gap.** `--min-gap-secs` (default 120) between the end of one call and the start of the next.
- **Idle only.** Before each call, and again after the gap, the driver looks for a Claude Code
  transcript (`~/.claude/projects/**/*.jsonl`) written in the last `--quiet-secs` (default 300). If
  one exists it refuses to start: exit status 3, nothing started, to be run again later
  (`--wait-idle-secs N` waits up to N seconds instead). **This is a heuristic.** It sees any session
  that did something recently, subagents and background work included; it cannot see a session that
  is open and silent for longer than the quiet window. `--no-idle-check` turns it off and the holder
  owns that choice. The driver's own calls write no transcript.
- **Limits.** A limit answer is not an attempt: nothing was spent and nothing is counted. The driver
  waits until the reset time in the answer (`resetsAt`-style fields, or the older `limit
  reached|EPOCH` text) plus a margin; with no time in the answer it backs off 15, 30, then 60 minutes.
  If a wait would pass `--limit-ceiling-secs` (default 8 h) it stops with exit status 4; the journal
  is intact and the same command resumes. Overloaded and similar transient answers, and any other
  failure, are retried once and then voided.
- **Resume.** The journal's last line per key wins; a void entry is finished unless `--retry-void`.

## Records and the report

One line per entry, `nazm.token-bench/1`: key, task, arm, repeat; `outcome` (`accepted`, `rejected`,
`budget_exceeded` with `turns` or `wall`, `void`); `verdict` (`pass`, `wrong_answer`, `compile_error`,
`crash`, `case_timeout`, `missing_solution`, `not_run`) and cases passed of total; tokens in, out,
cache creation and cache read, each `null` when not reported; turns; Claude Code's duration and the
driver's wall clock; the notional cost Claude Code computed; the model asked for and the models that
answered; the Claude Code version; invocations and seconds waited on limits; digests of the solution
and the task set. A start record, `run.json`, carries the commit (and whether the tree was dirty),
the task-set digest, the configuration and the language tools' versions.

Acceptance means a pass of every hidden case within both budgets. A correct answer past the turn or
wall budget is recorded with its verdict and is not accepted: the budgets are part of "the same
budget". A result without usage is **void** (reason `usage_missing`), with whatever figures it did
carry; missing cost data never becomes zero. A run killed at the wall-clock timeout has no usage by
nature: it is `budget_exceeded`, its tokens are `null`, and every total that includes it is marked a
lower bound.

The report has the model(s) and Claude Code version in its header, the commit, the digest; a per-arm
table (attempts, accepted, acceptance, voids, void rate, over turns, over wall); fresh tokens (input,
output and cache creation) over all attempts divided by accepted solutions, cache reads on their own
line, never alone; cost as three lines (model charges, notional USD from list prices and not billed on
a subscription; execution infrastructure, not measured; human intervention, none); median turns and
wall clock; a per-task table; failure modes; ratios between arms as point figures. It says it is a
trial when there are fewer than thirty entries per arm, applies no decision rule, and says the
results are for this model, version, tasks and configuration only. It says nothing about any other
vendor's models.

## Not decided here, and the risks

- **Is `--max-turns` honoured by this Claude Code?** `claude --help` (2.1.332) does not list it, but
  the flag is accepted. The driver passes it and also counts a result's `num_turns` and `error_max_turns`
  subtype against the budget, so a flag that did nothing is caught after the fact, not before.
- **The exact flags have not been run against the real `claude`** (this session shares the same
  subscription and the task forbids it). They are checked against `claude --help` only. The first
  entry of the trial (`--limit 1`) is also the check; the holder should read its `raw/` output and
  `results.jsonl` line before letting it continue.
- **Model and effort** are pinned by `--model` (required) and `--effort`. The pre-registration, not
  this change, names the values.
- **The cost is notional.** On a subscription the dollar figure is a list-price computation and a
  usage limit is the real ceiling; the limits are not published in a form the driver can read, so it
  can only react to them.
