# Testing

Step 10 of the fix plan. `nazm test` runs recorded outputs, `@test` and `@fuzz`. What it lacks, next to Hypothesis, `cargo fuzz`,
`go test -cover` and `loom`:

- **Typed inputs and small counterexamples.** `@fuzz` takes `Bytes` alone, and reports the number of the failing case, not the input.
- **Saved failures.** An input that failed once is not tried first next time.
- **Snapshots.** An expected text is written by hand in the test, or is a whole program's output.
- **Coverage.** Nothing says which lines no test ran.
- **Schedules.** A program with tasks is tried in one order under the interpreter and in whatever order a build gives.
- **Sanitizers.** The runtime's C and a program's own C are never run under the address, undefined-behaviour and thread sanitizers.

Nothing here changes what a program means. No new authority: a test holds what its parameters ask for, as today.
