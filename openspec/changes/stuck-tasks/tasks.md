# Tasks

## A. Standard input
- [x] A.1 Reproduced: 60 of 60 runs hang at 1, 2 and the default number of workers
- [x] A.2 The parked read, the readers' wait, `nz_os_in_ready` on macOS, Linux and Windows; runtime ABI 70
- [x] A.3 Test in the suite: silent, shared and ended input, under the pool and a thread per task
- [ ] A.4 Run on Windows 10 and 11 (12 of 12 on each, 2027-01-01; the old runtime hangs there too), and Linux
- [x] A.5 Mutation entries: 4, each applied by hand and caught (2027-01-01)
- [ ] A.7 Quiet timing of reading a large file from a task
- [ ] A.6 Named pipes and devices opened by path

## B. A stuck group
- [x] B.1 The table of a spawn site's channels; the channels a frame owns at a join
- [x] B.2 The search, in the monitor; `N0420`; its texts
- [x] B.3 Tests: groups named; slow programs, timers, sockets, children and channels sent through channels not named
- [ ] B.4 The A/B against main, 1% at most
- [x] B.5 Specification, diagnostics, limitations
- [x] B.6 Mutation entries: 10, each applied by hand and caught (2027-01-01). Without the look's check for a program that
  supervises nothing changes, as such a program's spawns list no channels: no entry; `quiet-supervised` holds the behaviour
- [x] B.7 One worker and the interpreter: left out, documented (decisions log, 2027-01-01)
- [ ] B.8 Windows and Linux
