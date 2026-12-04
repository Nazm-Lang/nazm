## Why

`wasm-toolchain` W4 (task 4.3, 2026-12-02) ran 101 corpus programs through the Nazm-built toolchain
for `wasm32-wasip1` and found 31 refused by name, 16 of them for **numbers** and 4 for **hosted
base**: a WASI program could not print a `Float`, read one, or print most unsigned integers, and
could not use an atomic. Those are not corners. `{x}` on a `Float` is the first thing a program that
computes does.

What is wrong, found 2026-12-03 from the code and by building the corpus with the frozen seed's
`nazm build --target wasm32-wasip1` (which refuses the same programs in the same words, so the
toolchain was faithful to the seed):

1. **Numbers.** "Numbers" is the runtime part `Numbers` (`runtime_parts`, from the registry in
   `crates/nazm-runtime/src/lib.rs`): `nz.format_u64`, `nz.format_fixed`, `nz.format_float`,
   `nz.float_parse` and `nz.float_parses`. The hosted runtime defines them in one text
   (`core.rs` `NUMBER_RUNTIME`, `rt_core_NUMBER_RUNTIME`). The WASI runtime (`wasi::emit_runtime`, ported
   as `emit_wasi_runtime` in `rtgen.nz`) never includes that text, so every unit that names one of them
   names a symbol nothing defines, and `wasi_unhosted` (the port of `freestanding_refusals`) refuses it.
   Not including it was deliberate and has a reason: `NUMBER_RUNTIME` is not self-contained. It calls
   the C library's `snprintf` (`%.*f`, `%.*e` and `%lld`), `strtod`, `strtof` and `atoll`, and a WASI
   module has no C library (D5 of `wasm-toolchain`: no WASI libc, the runtime defines every C function
   its parts call). Of the 16 programs, 6 name only `nz.format_u64`, which needs none of those (it is
   plain IR in the same text); 10 name `nz.format_float` or `nz.format_fixed`, and one of them also
   `nz.float_parse`.
2. **Hosted base.** `nz.atomic_load`, `nz.atomic_store`, `nz.atomic_swap` and `nz.atomic_cas` are the
   registry's `Base` part, defined by every hosted runtime and every board's (`board.rs`
   `ATOMIC_RUNTIME`, "LLVM makes each the plain access it is with one task"). The WASI runtime never
   included the text, and `Base` is where a symbol with no definition lands, so it reads "hosted base".
   Four programs name them; three of those (`httpd.nz`, `idle.nz`, `spawn.nz`) also reach tasks, channels
   or the network and stay refused for those. One, `toolchain/codegen/tests/programs/values.nz`, is
   refused for atomics and numbers alone.

The corpus, by part, before this change (101 programs; a program may name several parts):

| refused for | programs |
| --- | --- |
| tasks 13, channels 12 | WASI preview 1 has no threads |
| numbers 16 | `nbody`, `arrays`, `bytes-text`, `collections-encoding`, `numbers`, `r1-derive-order`, `r1-strings`, `seeded-random`, `calls`, `conversions`, `floats`, `guards`, `narrow`, `values`, `wide`, `widths` |
| hosted base 4 | `httpd`, `idle`, `spawn`, `values` |
| 128-bit integers 3 | `conversions`, `narrow`, `wide` |
| C library 2 | `floats` (`fmax`, `fmin`, `round`), `narrow` (`fmaxf`, `fminf`) |
| TLS 1, networking 1, C pointer (`N0381`) 2 | not this change |

## What Changes

- **A C library for the number runtime.** `rt_wasi_NUMBER_LIBC`, a text of LLVM IR defining `snprintf`
  (for exactly the three formats the number runtime uses and the general `.N`/`.*` precision),
  `strtod`, `strtof` and `atoll`, with no library beneath it. It is exact where C's is: a double's
  decimal expansion is produced digit by digit from its bits and rounded half to even; a decimal
  string is read to a 55- to 57-bit quotient by long division on a big number and rounded half to even
  into a double or a float directly (a float is not rounded twice). `wasi-number/wasi_number.c` is its
  reference source; `wasi-number/check.c` compares it with the host's C library over millions of doubles,
  floats and strings (zero differences is the bar).
- **The WASI runtime includes the number runtime** where a program reaches it: `rt_core_NUMBER_RUNTIME`
  (the hosted text, unchanged) and `rt_wasi_NUMBER_LIBC`. Nothing the seed could build changes byte for
  byte: a program the seed builds reaches no number symbol (it would have been refused), and the new
  need is only emitted where reached.
- **The WASI runtime includes the atomic built-ins** where a program reaches them: `rt_board_ATOMIC_RUNTIME`,
  unchanged. They lower to plain loads and stores (D2), as for any target without threads.
- **128-bit integers stay refused**, by name: the wide part's division and float conversions are
  compiler-rt routines (`__udivti3`, `__floattidf`, `__fixdfti`) that a module with no library does not
  have, and writing them is a separate change.
- **The spec's *WASI* section** says what a WASI module now has (numbers, atomics) and what it still has
  not (128-bit integers), before any code changes.
- **Evidence:** the corpus run (`cargo xtask contained --profile p4t4 wasi-run`) again: every newly built
  program agrees with its native answer byte for byte, and the refused count drops.

## Capabilities

### Modified Capabilities
- `wasm-toolchain`: a WASI program may format and parse numbers and use the atomic built-ins.

## Impact

`toolchain/pipeline/` (`rtgen.nz`, `rtext.nz`, `ops.nz`, `main.nz`, `objcache.nz`,
`tests/runtime_text.py`, a new `wasi-number/` directory), `docs/user/spec.md` (*WASI*) and the
generated `toolchain/commands/docsdata.nz`, `toolchain/selfbuild/wasi-run.sh`'s expectations if it
names the refused count. The frozen seed (`crates/`) is untouched. The hosted runtime's texts and its
digest are unchanged; the runtime ABI is decided in D4.
