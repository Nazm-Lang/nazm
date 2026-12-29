Branch `handoff-placement`, cut from `7345d622`. Evidence is instruction counts and trace counts only; the
timed A/B is the main session's (`design.md` §6).

## 1 — Find the cause

- [x] 1.1 Mode counts of `channels`, `pingpong`, `fanin` 1/8/16, `spawn` and `primes` on `main`, 20–60 runs each under `NAZM_SCHED_TRACE`, classified by how many workers park tasks (`design.md` §2)

## 2 — The change

- [x] 2.1 `main`'s spawns 64 at a time to one worker (D1)
- [x] 2.2 Steal only from a worker holding 64 or more, or whose activity count has rested 20 µs while it ran a task; the count moved by a channel's 64th positions and a task's spawns (D2)
- [x] 2.3 Helpers: `nz.pool_help` and `nz.pool_rouse`, called once per busy spell, by a thief, and by `main` at the second spawn of a run (D3)
- [x] 2.4 Trace counts `wake_near`, `wake_across`, `help`; `sched.sh`'s pattern (D4)
- [x] 2.5 Runtime ABI 68: `rb_abi_revision`, `stability.md`, §7.84 amendment, `tests/expected.txt`

## 3 — Evidence and checks

- [x] 3.1 `toolchain/commands/tests/sched-placement.sh` and `placement/placement.nz` (pair, pingpong, fanin, barrier)
- [x] 3.2 Mode counts and instruction counts after, against `main`, interleaved; `performance-log.md`
- [x] 3.3 Mutants in `xtask/mutations/mutations.toml`, each applied by hand and seen killed by `sched-placement.sh`
- [x] 3.4 `cargo fmt --check`, `cargo lint`, `cargo xtask check`, `cargo nextest run --workspace`, the host mini-runner of `sched.sh`

- [x] 3.5 Liveness without preemption: the monitor wakes a helper for a worker held 10 ms, and a spinner takes from it at once. The case built with and without it (the mutant), aarch64 Linux, 40 runs each, 2 s allowed: without, 2 hung at 4 workers and 19 at the default; with, none

## 4 — For the main session

- [x] 4.1 Timed A/B of `channels`, `pingpong`, `fanin` and `spawn` against `main` in a quiet window (target: median within 1.3x of the best run): met by all six; `fanin 1` is 11% slower than `main`, accepted 2026-12-28 (performance log, decisions log)
- [x] 4.2 `cargo xtask contained sched`, `selfhost` and `selfbuild` on this branch: all passed at `f3662255` (2026-12-29)
- [x] 4.3 The scheduler suite on Windows (2026-12-29, `f3662255`, LLVM -O2, and -O0 for the pool, `select`, `fs.*` and deadlock cases, on one PC): 2,033 of 2,075 runs give the recorded answers; the other 42 are the harness's. 12 start `bash`, which the PC has not (12 of 12 agree with PowerShell children); 20 pass a 10,000-character argument, over `cmd`'s 8,191 (31 of 31 agree with 7,000 tasks); 10 built at -O2 a case that says not to be (-O0 agrees)
