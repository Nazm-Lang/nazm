# Tasks

## A. Standard input
- [x] A.1 Reproduced: 60 of 60 runs hang at 1, 2 and the default number of workers
- [x] A.2 The parked read, the readers' wait, `nz_os_in_ready` on macOS, Linux and Windows; runtime ABI 70
- [x] A.3 Test in the suite: silent, shared and ended input, under the pool and a thread per task
- [x] A.4 Run on Windows 10 and 11 (12 of 12 on each, 2027-01-01; the old runtime hangs there too), and Linux (CI, x86_64
  and aarch64, 2027-01-01)
- [x] A.5 Mutation entries: 4, each applied by hand and caught (2027-01-01)
- [x] A.7 Quiet timing of reading a large file from a task: as before (2027-01-02, `docs/internal/performance-log.md`)
- [x] A.6 Named pipes and devices opened by path; also a file's lock, a child's end and a name's look-up (ABI 73,
  2027-01-01): 108 runs on macOS, 180 on Linux arm64, 45 on emulated x86_64, none wrong

## B. A stuck group
- [x] B.1 The table of a spawn site's channels; the channels a frame owns at a join
- [x] B.2 The search, in the monitor; `N0420`; its texts
- [x] B.3 Tests: groups named; slow programs, timers, sockets, children and channels sent through channels not named
- [x] B.4 The A/B against main, 1% at most: 2027-01-01, macOS aarch64, interleaved with an old-against-old control, before the
  search went by the clock. CPU time: `fanin` -0.9% to +0.5% (eight senders or one, one worker or eight); a scope in a loop, one
  worker, +0.5% [0.0, +1.1]. Instructions: `channels` and `pingpong` 0.0%. A scope in a loop on eight workers is not settled by
  time (old against old ranges from -4.2% to +7.2%); its instructions are +0.5% in the median, +1.2% in the least of nine
- [x] B.5 Specification, diagnostics, limitations
- [x] B.6 Mutation entries: 10, each applied by hand and caught (2027-01-01). Without the look's check for a program that
  supervises nothing changes, as such a program's spawns list no channels: no entry; `quiet-supervised` holds the behaviour
- [x] B.7 One worker and the interpreter: left out, documented (decisions log, 2027-01-01)
- [x] B.8 Windows and Linux: in CI on macOS, Windows and Linux, x86_64 and aarch64 (2027-01-01)
- [x] B.9 A look that finds a lock taken is made again 10 ms later, not a second later, and by the clock after the nap
  (2027-01-01). Found by reading, after one unexplained miss of the test; the miss was not reproduced in 480 runs of the old
  runtime, so whether this was its cause is not known. The test now says how long the run took