## 1. The change

- [x] 1.1 This change: proposal, design, tasks, spec

## 2. The default and the escape hatch

- [x] 2.1 `build_command` chooses the backend when `--backend` is not given (`bd_default_backend`); `--backend` has no default
- [x] 2.2 `NAZM_BACKEND=llvm|nazm`; another value is refused with status 5; the flag beats the variable
- [x] 2.3 The help text of `--backend` says what the default is; `build.sh` runs the Nazm side with `NAZM_BACKEND=llvm` and compares help without that option

## 3. The warm cache

- [x] 3.1 `pipeline --abi` and `--generator-id` (flags before the command), used by `build`, `put`, `backend` and `shipped`
- [x] 3.2 The driver's stage memo (`stage-memo/` in the user cache) and its use for the pipeline, the probe, `put` and `llvm-get`'s identity
- [x] 3.3 `NAZM_BUILD_TRACE=1`

## 4. Tests

- [x] 4.1 `toolchain/commands/tests/default-backend.sh`: the choice table, default against `--backend llvm` on the run, trap and code generator programs (standard output, standard error, exit status), and the cold and warm work counts for both backends
- [x] 4.2 `toolchain/pipeline/tests/run.sh`: `--abi` with the true contract changes no identity, another contract does

- [x] 4.3 The implicit choice is by size (`bd_sized_threshold`, D6); the trace says which and why; `default-backend.sh` checks a small and a large program

## 5. Not done, and whose

- [x] 5.1 Timed 2026-12-21 (performance log): the target, cold `-O0` at least 2x faster than LLVM `-O0`, is not met
      (1.15x on words, 1.23x on the pipeline, 0.76x on hello), so `nzcg` is the default by size only
- [ ] 5.2 The contained gates (`build.sh`, pipeline `run.sh`, selfhost, bootstrap): the main session
