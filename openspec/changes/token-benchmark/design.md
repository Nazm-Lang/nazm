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
  of standard input into a variable and does nothing else (Nazm's carries `main`'s `io: IoCap`,
  because that is how a Nazm program reads input; since 2026-11-30 in the spelling the quick
  reference teaches, `bytes_to_str(io_stdin_read_all(io).unwrap_or(bytes_new(0)))`).
- **Equal budgets.** The same turn budget and wall-clock timeout for every arm, and the same model,
  effort and tool access; they are written to `run.json` and a resume must match.
- **Arms differ only where the protocol allows.** The language, its tools (`check`, `run`) and, for
  Nazm, a context file: Nazm is not in a model's training data as Python and TypeScript are, so its
  arm is given a published page in the sandbox, and the tokens spent reading it are counted. This is
  the arm's honest cost, not a hidden advantage. The first full trial gave it the whole guide
  (`docs/user/guide.md`, ~75 KB); since 2026-11-30 it is the one-page quick reference
  (`docs/user/quick-reference.md`, ~7 KB), with the guide and the specification reachable through
  `nazm docs` (*What the first full trial spent*, below). Whatever the arm is given must be a page
  the project publishes to every user.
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

## What the first full trial spent (2026-11-30), and what changed

The full trial (5 tasks x 3 arms, Sonnet 5.5 at medium effort, Claude Code 2.1.332, Homebrew `nazm`
0.11.0; `~/nazm-token-trial-full`) accepted 5 of 5 in every arm. Nazm spent 44,344 fresh tokens per
accepted solution, median 12 turns; Python 2,520 and TypeScript 2,506, 3 turns.

**No transcript exists.** The driver ran with `--output-format json` and `--no-session-persistence`,
so each `raw/` file is the result object alone and Claude Code wrote no session file (the
`~/.claude/projects/*-nazm-token-trial-full-sandboxes-*` directories are empty). The table below
is read from what is left: each result's usage and its closing text, the solutions, the stub, the
guide, and the diagnostics reproduced against the same `nazm` 0.11.0. Token counts of documents
are estimates at ~3.7 bytes a token, not a tokenizer's.

| Where | Evidence | Size |
| --- | --- | --- |
| Context every arm pays | Python and TypeScript end at 7.7-8.2K tokens of context after 3 turns | ~6.2K tokens, the same in all arms |
| Reading the guide | `NAZM_GUIDE.md` is 74,532 bytes, two-thirds of it (lines 507-2089) the syntax reference generated from the grammar; the Read tool adds line numbers | ~20K tokens per entry, about half of what Nazm adds |
| Everything else Nazm adds | Nazm ends at 45.9-49.0K tokens of context (cache creation 39.7-43.2K) | ~20K tokens per entry: probes, failed runs, rewrites, lookups |
| Standard input | The guide never mentions standard input (no `stdin`, `io_stdin_read_all` or `io_stdin_lines`) and teaches `read_file("in.txt")`. 4 of 5 results say `read_file("/dev/stdin")` was refused (`N0407`) and they fell back to `os_stdin()` + `os_read` in chunk loops; all 5 dropped the stub's working `io_stdin_read_all` | 1-2 turns and a rewrite per entry |
| API names | The guide names `@std/hashmap` and `@std/sort` but lists no functions; word-freq "didn't find their APIs in the guide" and hand-wrote two merge sorts (191 lines) | the largest output, 4,336 tokens |
| Low-level code | Solutions are 42-191 lines of byte loops (`bytes_get`, `i = i + 1`) against ~10 lines of Python; the language has `for line in …`, `s.split(" ")`, `m[k] += 1`, `println(f"…")`, none of it shown together in the guide | output 2.4-4.3K tokens per entry against 0.3-0.8K |
| Diagnostics | Reproduced: `N0201` "`X` is not a function" with no help for `io_stdin_read_all` without its `use`, `str_split`, `parse_int`, `len`, `read_line`; `v.sort_by(…)` on a `List[Str]` gives `N0605` and four follow-on errors, one suggesting `\|a: Int\|` | a failed `nazm check` round each |
| `read_file` on a pipe | `nz.read_file` measures the file with `fseek`/`ftell`, which a pipe refuses; the runtime is the frozen seed's (`crates/nazm-runtime/src/core.rs`), and the interpreter's `read_file` calls the same runtime, failing at `toolchain/interp/builtins.nz:283` instead of the program's line | not fixable without the seed |

What changed, biggest cause first:

1. **`docs/user/quick-reference.md`**, a published page (in `SUMMARY.md`, linked from the guide):
   a whole program, standard input, output, control flow, strings, lists, maps, `Option` and
   `Result`, records and enums, names from other languages, and the refusals a newcomer meets. Every
   example was run on `nazm` 0.11.0, compiled and interpreted. The Nazm arm's context is this page
   instead of the guide (`arms.toml`), and its note points at `nazm docs` for the rest.
2. **The stub** reads standard input in the page's spelling, so what the agent sees first is what
   the page teaches.
3. **`N0201`'s help** (`compiler/sema.nz`, `unknown_fn_help`): a function of a standard module not
   imported names the `use` it needs; a name other languages use (`len`, `str`, `int`, `input`,
   `read_line`, `sorted`, `puts`, …) gets Nazm's spelling; a near name that exists is offered
   (`str_split` → `text_split`, `parse_int` → `text_parse_int`). Only the help changes, never the code
   or the message. It reaches users with the next toolchain, not the installed 0.11.0.
4. **`diagnostics.md`** says that `N0407` from `read_file("/dev/stdin")` means standard input is read
   with `@std/io`.
5. **The driver keeps a transcript**: `--output-format stream-json --verbose`, the whole stream saved
   as `raw/KEY.N.jsonl`, so the next trial can be read turn by turn. When a run fails, the tools'
   output in the stream is not searched for limit words (a file saying "rate limit" is not a limit).

Not changed: `read_file("/dev/stdin")` itself (it needs the seed's runtime, or a codegen lowering
that would make `read_file` two implementations), and no new standard-input function, since
`io_stdin_lines` and `io_stdin_read_all` already exist and were only undocumented.

## The second trial (2026-12-02): after the quick reference

The same pins as the first (5 tasks x 3 arms, one repeat, Sonnet 5.5 at medium effort, `--max-turns`
30), with what *What changed* lists: Claude Code 2.1.334, Homebrew `nazm` 0.11.0, the task set at
digest `1ee1a07c…`, the driver at `324087b6`; `--limit 1` first, then the rest into the same `--out`
(`~/nazm-token-trial-4`; `run.json` says `tree_dirty`, for the untracked prompt folders only). All 15
accepted, verdict pass. Each session's stream is kept (`raw/KEY.N.jsonl`), so this time the turns
can be read.

Means per accepted solution (fresh = input + cache creation + output):

| Arm | Fresh tokens | Cache read | Output | Turns |
| --- | --- | --- | --- | --- |
| Nazm, first trial | 44,344 | 288,221 | 2,929 | 12.0 |
| **Nazm, second trial** | **6,915** | **27,322** | **803** | **4.2** |
| Python, first → second | 2,520 → 2,230 | 13,363 → 13,562 | 579 → 531 | 3.0 → 3.0 |
| TypeScript, first → second | 2,506 → 2,739 | 13,547 → 13,368 | 678 → 694 | 3.0 → 3.2 |

Every Nazm entry fell alike (fresh 42.1-47.1K → 6.5-7.8K; turns 11-13 → 4-5), and the other arms did
not move, so the change is the Nazm arm's own, not the day's.

What the streams show: each Nazm session read `NAZM_QUICK_REFERENCE.md` once, wrote `solution.nz`
once, and ran it once or twice on `printf` input; **no tool call failed, nothing was rewritten, no
diagnostic was met**. Python and TypeScript do the same minus the read. The solutions are now
13-27 lines against Python's 3-20 (word-freq: 23 lines, against the first trial's 191 with two
hand-written merge sorts).

Where the rest goes: Nazm's sessions end at 11,970-12,183 tokens of context, Python's at
7,651-8,061. The ~4.2K difference is the quick reference (7,291 bytes) as the Read tool returns it,
carried through the remaining turns, plus the one extra turn that reading it takes. That is the
price of a language the model was not trained on, paid once per session; the page is the
smallest published text that got every entry right first time here, so it stays as it is.

What this run does not show: one repeat per cell, five small tasks, one model and one effort. The
ratio to Python (about 3x fresh tokens, 2x cache read) is a development-set observation, not the
protocol's result; the full run (`research/evaluation.md`) with repeats and a holdout set is what may
be quoted.

## Not decided here, and the risks

- **Is `--max-turns` honoured by this Claude Code?** `claude --help` (2.1.332) does not list it, but
  the flag is accepted. The driver passes it and also counts a result's `num_turns` and `error_max_turns`
  subtype against the budget, so a flag that did nothing is caught after the fact, not before.
- **`stream-json` with `--verbose`** is checked against `claude --help` only; the next trial's first
  entry (`--limit 1`) is its real check, as it was for the first flags. A stream's last result line
  is read exactly as the single object was.
- **The exact flags have not been run against the real `claude`** (this session shares the same
  subscription and the task forbids it). They are checked against `claude --help` only. The first
  entry of the trial (`--limit 1`) is also the check; the holder should read its `raw/` output and
  `results.jsonl` line before letting it continue.
- **Model and effort** are pinned by `--model` (required) and `--effort`. The pre-registration, not
  this change, names the values.
- **The cost is notional.** On a subscription the dollar figure is a list-price computation and a
  usage limit is the real ceiling; the limits are not published in a form the driver can read, so it
  can only react to them.
