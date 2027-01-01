# Finding problems

Step 11 of the fix plan. What a person has today when a Nazm program is slow, large, stuck or dead, next to Go's `pprof`, `perf` and a core file:

- **Slow.** `nazm profile` is the seed's: the Nazm toolchain refuses it. The seed's samples only on macOS, by another program, and names
  the innermost function, so nothing says who called it. There is no flame graph.
- **Large.** `NAZM_MEMORY_REPORT` counts what was allocated and given back, and not where.
- **Stuck.** A group of tasks that wait only for each other is named (`stuck-tasks`). Tasks that are merely slow, or wait for the outside, are not listed.
- **Stopping in it.** `--debug` describes functions, lines and variables of three types, was tried live under `gdb` on Linux alone.
- **Dead.** A failure prints its code and place. A fault in C prints nothing of Nazm's, and nothing is kept for whoever was not watching.

Nothing here changes what a program means, and a program built without these options has none of their code. Nothing is sent anywhere.
