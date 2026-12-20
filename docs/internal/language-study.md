# Language study: Nazm against 57 languages

Status: draft. The sections marked *(pending)* wait on the 2026-12-18 quiet-window run
(`bench/compare/language-study-window.sh`, three interleaved rounds + concurrency) and the Goose
head-to-head.

Asked for by the holder on 2026-12-13: rank Nazm against at least fifty languages, aspect by aspect.
For each aspect: how each language solves it, how Nazm does, whether Nazm's way is efficient, and
better approaches worth adopting. Evidence only: measured numbers from a quiet window, cited sources
for the rest. It feeds 1.0 planning.

## 1. Method

- **Host:** Apple M1 Pro, 10 cores, macOS 27.3. **Nazm measured:** `/opt/homebrew/bin/nazm` 0.12.0
  (the released build).
- **Programs:** `bench/compare/<language>/`. Every program prints its workload's `.expected` output.
  The check-only run on 2026-12-14 passed 325 rows across 57 languages with 0 failures.
- **Workloads:** hello (startup), fib (calls), words (strings and maps), nbody (floats), bintrees
  (allocation). Concurrency: spawn, pingpong, fanin, primes, idle (`concurrency_all.sh`).
- **Metrics:** wall time (minimum and median of 5 runs × 3 rounds), peak RSS, build time, binary
  size, lines of code. A safety column records what each build turns off (for example, Chapel
  `--fast` drops bounds, nil and overflow checks).
- **Quiet window:** background services paused, load under 2, no builds running, rounds interleaved
  in time.
- **Desk-only languages** (no runnable macOS toolchain): Mojo, Carbon, Hare, Roc, Lean 4, Jank.
  Skipped: Elm (no command-line I/O), PureScript (no package set).

## 2. Ranked table (quiet window 2, 2026-12-18 23:35 to 12-19 10:28)

Each language is ranked by its fastest variant: the median of the three round medians. Every
language's full table, with all variants, safety, peak memory, binary size and build time, is in
`language-study-data.md`. Nazm is the released 0.12.0 (`nazm build --opt-level 2`).

| workload | Nazm | rank | fastest | Nazm vs Rust | notes |
| --- | ---: | ---: | --- | ---: | --- |
| hello (start-up) | 1.6 ms | 4 of 57 | C, assembly, V: 1.6 ms | 0.84x | level with C |
| fib(35) (calls) | 43.8 ms | 17 of 57 | gfortran 3.4 ms (GCC removes most of the recursion); C 34.9 ms | 1.24x (0.99x vs Rust with overflow checks) | the gap is checked arithmetic |
| words (strings, maps) | 110 ms | 10 of 54 | Zig 46.9 ms, Goose 47.5 ms | 1.69x | 21 MiB vs Rust's 15 |
| n-body (floats) | 228 ms | 4 of 55 | Rust 154 ms, Zig 160 ms | 1.48x | faster than clang -O2 C (287 ms) |
| binary-trees, depth 18 | 1326 ms | 32 of 55 | Goose 187 ms (scope stacks), Java 340 ms | 0.99x | 2.5x Rust's memory (45 vs 18 MiB) |
| primes, 1 worker | 173 ms | 5 of 15 | Go 145 ms | 0.91x | |
| primes, 10 workers | 27.8 ms | 4 of 15 | Go 25.9 ms | 0.96x | |
| spawn 1,000,000 tasks | 428 ms | 3 of 16 | Node 172 ms, Go 258 ms | 0.026x | Rust and C use OS threads (13–17 s) |
| pingpong 100,000 | 97 ms (min 42) | 4 of 16 | Crystal 17 ms, Go 32 ms | 0.29x | **bimodal**: see 5.1 |
| fan-in, 8 senders | 143 ms (min 30) | 3 of 16 | Crystal 19 ms, Go 67 ms | 0.96x | **bimodal**: see 5.1 |
| idle memory per task | 1,215 B | 4 of 16 | C# 334 B, Kotlin 667 B, Node 950 B | 0.06x | Go 2,745 B, Erlang 3,111 B |
| HTTP, requests/s | 86,463 | 3 of 6 | Java 94,570, Go 93,005 | — | least server memory of the six (8.8 MiB; Go 20.8) |

Among the rows that check overflow and bounds as Nazm does, Nazm is first on start-up, equal to
checked Rust on fib, and behind checked Rust and Zig ReleaseSafe on words and n-body.


## 3. Per-aspect findings

Sources: `~/nazm-quiet/language-study/desk-A.md` and `desk-B.md`, folded in here with citations.

### 3.1 Run speed
Measured (section 2). Nazm sits in the C/Rust group on calls, floats and start-up. The gaps are
checked arithmetic on fib (24% against unchecked C or Rust, level with checked Rust), strings and
maps on words (1.7x Rust: hashing, string representation), and vectorisation on n-body (1.5x Rust
and Zig, which vectorise at -O3; Nazm's loops stay scalar under checked arithmetic, as
`limitations.md` says). Best in class: Rust, Zig, C with -O3, Fortran (GCC's interprocedural
optimisation took fib to 3.4 ms).

### 3.2 Memory use and allocation
Measured: binary-trees uses 2.5x Rust's memory at the same speed. Reference counting plus size
classes is efficient in instructions (the fewest of the malloc-style group at depth 19), but each
box's header and the absence of reuse cost memory. Best in class: arenas and scope stacks (Goose,
Zig ArenaAllocator, Odin), generational GCs on trees (Java, Haskell, OCaml: 340–515 ms), and
Perceus reuse (Koka, Lean 4). Desk A §2 and §8, desk B §3.

### 3.3 Start-up and binary size
Measured: start-up 1.6 ms (4 of 57, level with C); a 34 KiB hello. There is no size profile
(`-Os`, abort-on-failure). Best in class: C, assembly, Zig. Desk B §2–3.

### 3.4 Compile speed
Measured (fib, median of repeated builds; `language-study-data.md`): Nazm 422 ms without any cache
(every unit and the runtime compiled each build), 462 ms with the user cache warm; Go 58 ms, C 63 ms,
Rust 110 ms, Zig 7.2 s. Nazm's build is 7x C's. It pays for LLVM text going through clang and for the
runtime. The warm cache being no faster for a one-file program is itself a finding to look into. Best in class: Go, Zig's self-hosted backend, TinyCC (used by
Goose's `run`). Our own backend (`nzcg`) as the default for -O0 builds is the lever (desk B §1,
improvement 5).

### 3.5 Concurrency and supervision
Measured: spawning 1M tasks takes 428 ms (3 of 16), idle tasks cost 1,215 B each (4 of 16), primes
scale 6.2x from 1 to 10 workers, and HTTP throughput is 86k requests/s at the lowest server
memory. pingpong and fan-in are **bimodal** (fastest run 42 and 30 ms, medians 97 and 143 ms): a
hand-off split across two workers costs about 2x. Crystal (one thread, fibres) is fastest at
hand-off; Go is steady. Supervision (scopes, restart policies) is ahead of every language here
except Erlang/Elixir; deadlock detection (SV8) is still missing. Desk A §3.

### 3.6 Memory safety
Nazm checks overflow, bounds and memory, and refuses data races at compile time. Among the 57
languages only Rust (checked builds) matches that set, and Rust needs `unsafe` for arenas. Chapel
`--fast`, Zig ReleaseFast and C/C++ drop checks to win time. Desk A §1.1, §2.

### 3.7 Error handling
Typed results with `?`, no exceptions. Same family as Rust and Swift; better than exceptions on
predictable cost. Gap: the failure path's unwinding cost (`limitations.md`); Goose's checked
non-local return is worth studying. Desk A §4.

### 3.8 FFI
Narrower than Rust, Zig or Goose: no floats or fixed-width integers on imports, no `{ptr,len}`
slices, no bindgen. Desk A §5, idea 4.

### 3.9 Tooling and beginner experience
One binary with formatter, LSP, test runner and documentation, and JSON schemas for every output.
Missing: a remote registry, a published editor client, `explain`, a playground and a REPL. Best in
class: Cargo, Go, Deno, Elm. Desk B §4–5.

### 3.10 Cross-compilation and reproducibility
Nine targets, but cross builds need clang and the host's linker. Zig and Go ship self-contained
cross toolchains. Builds reproduce byte for byte on one host, unsigned. Go's two-system bit-match
and Sigstore signing are the bar. Desk B §6–7.

## 4. Goose head-to-head

Goose (v2026.6, `goose build`, clang) was timed at its published size, binary-trees depth 19:
hyperfine with 10 runs and a warm-up, background services paused. Raw data:
`~/nazm-quiet/goal1218/goose-d19/`.

| | wall time, median | peak memory | instructions |
| --- | ---: | ---: | ---: |
| Goose (scope-stack bump allocation) | **372 ms** | 25.5 MiB | 3.8 G |
| Go (GC) | 1,718 ms | 58.7 MiB | 61.6 G |
| Zig (allocator) | 2,529 ms | 33.8 MiB | 44.6 G |
| **Nazm 0.12.0** | 2,677 ms | **87.1 MiB** | **32.0 G** |
| Rust (`Box`) | 2,691 ms | 33.8 MiB | 41.4 G |
| C++ (`new`/`delete`) | 2,958 ms | 33.6 MiB | 45.1 G |

- Goose's claim holds in direction. On this host its C++ baseline is 2,958 ms against the
  3,208 ms Goose published, and Goose itself is 372 ms against 206 ms published (different hosts).
- Nazm's speed equals Rust's with the fewest instructions of the malloc-style group. The whole
  gap to Goose (7.2x) is the allocation strategy: Goose frees each scope's nodes at once from a
  bump stack. Nazm's memory (2.6x Rust's) is the box representation.
- **Adopt:** region or scope allocation for trees that die together (escape analysis decides
  which), and a smaller box header. It is the largest single gain the study found. Rust's arena
  control (235 ms in Goose's own table) shows that a safe language reaches the same speed this way.
- The stale doc figure ("1.7x C's time and 5.5x its memory", `docs/user/performance.md`) is now
  1.15x C's time and 2.5x its memory at depth 18.


## 5. Improvements, ranked by measured gain per unit of effort

### 5.1 Compiler output (speed)

Ranked by measured gain per unit of effort.

| # | improvement | measured gap it closes | effort | evidence |
| --- | --- | --- | --- | --- |
| 1 | Region or scope allocation for trees that die together, plus Perceus-style reuse and a smaller box header | binary-trees: 7.2x to Goose, 2.5x Rust's memory | L | section 4 |
| 2 | Strings and maps: hashing, string representation, map growth | words: 1.7x Rust, 2.3x Zig (#140 since: −9.6% instructions, −60% memory; 871M against Rust's 649M) | M | section 2 |
| 3 | Vectorisation: range analysis to hoist overflow and bounds checks, then -O3-style loop vectorisation (a SIMD type later) | n-body: 1.5x Rust and Zig | M | section 2; `limitations.md`. *Since (S2, 2026-12-19):* no check was left in the optimised loop; the inner loops were rolled, and unroll hints took n-body from 2,291M to 1,256M instructions (Rust 1,195M): `performance-log.md` |
| 4 | Fix channel hand-off placement (bimodal pingpong, fan-in and channels) | median 2–3x the best run | M | below |
| 5 | Cold build: `nzcg` for -O0, and a warm user cache that actually saves time on a one-file program | fib build 7x C's; the warm cache is no faster than cold | M | 3.4 |
| 6 | PGO and ThinLTO on Linux and Windows | expected 2–14% (Go's PGO) | M | desk B |
| 7 | Own backend (`nzcg`) toward LLVM -O2 | see below | XL | below |

**Channels A/B** (B2; 30 interleaved runs per side through `host-run`; raw data
`~/nazm-quiet/goal1218/quiet2/`). Main is compared with two variants: `00fa80fa`'s inbox switched
off, and `4e35b066`'s wake-once undone. Results, median (fastest run) in ms:

| program | main | inbox off | wake-once undone |
| --- | --- | --- | --- |
| channels | 39.7 (11.8) | 38.6 (12.0) | 40.8 (12.0) |
| pingpong 100,000 | 87.9 (44.2) | 87.6 (43.8) | 89.2 (43.3) |
| fan-in 8 | 144 (89) | 127 (47) | 114 (31) |
| spawn 1,000,000 | 470 | **1,487** | 475 |

Neither suspect explains the bimodal channel times, which all three sides share. The inbox is worth
3.2x on spawn and stays. The load rose during the fan-in rows; fan-in needs a quiet re-run before
the wake-once change is judged. **No 0.12.0 regression on a quiet host** (2026-12-19). The 12-13 reading (0.12.0 median 28.2 ms against 17.0)
came from a loaded host. Interleaved on a quiet host through one fixed `host-run`, with about 300 runs each over 4
sessions:

| channels -O2 | min | median | mean | p90 | share > 25 ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| 0.11.0 (`fdead3a9`) | 12.0 | 20.7 | 24.7 | 51.8 | 0.28 |
| 0.12.0 (`3e8e2713`) | 11.8 | 22.7 | 22.5 | 38.6 | 0.38 |

The median moves by +2 ms, while the mean is 9% lower and p90 is 26% lower. A first-parent bisect could not separate the
two from session to session: the slow share ranged 0.21–0.36 for 0.11.0 and 0.29–0.50 for 0.12.0. It was stopped
with no culprit. What is left is item 4 itself: the hand-off placement that makes every version trimodal (about
12 ms on one worker, 21 ms, and 25–60 ms across cores).

**Own backend against LLVM** (B4; released 0.12.0, the same source built with `--backend nazm`
and with LLVM; the outputs agree byte for byte; hyperfine with 15 runs):

| workload | `nzcg` | LLVM -O2 | `nzcg` slower by |
| --- | ---: | ---: | ---: |
| fib | 116.5 ms | 44.3 ms | 2.6x |
| words | 488.8 ms | 110.8 ms | 4.4x |
| binary-trees 18 | 2,773 ms | 1,342 ms | 2.1x |
| n-body | 5,524 ms | 229 ms | **24x** |

Replacing LLVM is therefore far off. The order: floats (register allocation for float values,
no memory round trips: the 24x), then integer code (inlining, register allocation: 2–4x), then
loops (LLVM's -O2 pipeline). Until `nzcg` is within about 10% of LLVM on this suite, LLVM stays
the optimising backend, and `nzcg`'s first job is fast -O0 builds (item 5).

### 5.2 Dependency replacement (rewrite in Nazm)
Holder's direction, 2026-12-18: a third-party dependency that needs optimising may be rewritten
in Nazm, LLVM included. Inventory: `~/nazm-quiet/language-study/deps-inventory.md`. TLS and
crypto are replaced only once the Nazm version passes the published test vectors, matches the
original on the same inputs, and has been fuzzed; until then the original stays as the reference.

What ships: the release archive holds no Rust (`scripts/release-archive.sh`: the seed is never
packaged), so the 238 external crates in `Cargo.lock` touch only the seed and development. A
Nazm-built toolchain still reaches outside at run time for clang (LLVM IR, assembly, link),
`wasm-ld`, host TLS (OpenSSL 3 / SecTrust / SChannel) and `ssh-keygen` (attestation).

| # | replace | shipped? | exposure | effort | already in Nazm | note |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | seed crates as a block: serde, JSON, TOML, clap, LSP, MCP (`rmcp` alone pulls 91 packages), tracing | seed only | medium | follows the seed's retirement | `library/std/{json,toml,args,log}.nz`, `toolchain/commands/{lsp,mcp}.nz` | retiring the bootstrap compiler removes most of it |
| 2 | Cranelift | seed only | low | in progress | `toolchain/codegen/*.nz` (`nzcg`) | decided (R9) |
| 3 | blake3 crate | seed only | medium (digests key every cache) | S | `library/std/blake3.nz` | |
| 4 | cstree | seed only | low | M | `compiler/syntax.nz` | |
| 5 | `ssh-keygen` (Ed25519/SSHSIG) | yes (attestation) | medium | M | none | needs RFC 8032 vectors |
| 6 | system linker / `wasm-ld` | yes | low–medium | L | `nzcg` writes Mach-O/ELF/COFF objects | ranks higher once link time is measured |
| 7 | LLVM (through clang) | yes | medium | XL | `nzcg` (experimental) | only after `nzcg` matches LLVM -O2 (5.1) |
| 8 | TLS and X.509 | yes | **high** | XL | socket wrapper only | RFC 8446, Wycheproof and CAVP vectors, differential runs against OpenSSL, fuzzing; until then the OS libraries |

Inventory with citations: `~/nazm-quiet/language-study/deps-inventory.md`.

### 5.3 Language and design ideas worth adopting
From desk A §8 and desk B's top 10, re-ranked with the measurements:
1. Region or scope allocation, plus Perceus-style reuse of uniquely owned boxes (binary-trees: 7x
   time to Goose, 2.5x memory to Rust).
2. Moving unique mutable data between tasks without copying (Pony `iso`, a Rust move).
3. FFI reach: floats, fixed-width integers, `{ptr,len}` slices, and a refusing bindgen.
4. An opt-in fail-fast scope (Kotlin, JEP 505) and deadlock detection (SV8, #94).
5. Typed index types with bounds checked once (Goose `u32 in pool`).
6. Beginner surface: `nazm explain`, a playground and a REPL (Elm, Rust).
7. Self-contained cross toolchain: bundled lld and cached sysroots (Zig).
8. Independent rebuild verification and keyless signing (Go, Sigstore).

## 6. Gaps and limits of this study
