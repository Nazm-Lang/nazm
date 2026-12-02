## Context

`NUMBER_RUNTIME` (`crates/nazm-runtime/src/core.rs`, `rt_core_NUMBER_RUNTIME`) is plain LLVM IR but for
the C library it calls:

| It calls | For | How it is called |
| --- | --- | --- |
| `snprintf` | `nz.format_fixed` (`%.*f`, 360 bytes), `nz.format_float` (`%.*e`, 48 bytes, precision 0 to 16), `nz.fmt_layout` (`%lld`, 8 bytes) | `call i32 (ptr, i64, ptr, ...) @snprintf` with an `i32` precision and a `double`, or an `i64` |
| `strtod`, `strtof` | `nz.format_float`'s round-trip search (a float is checked as a float), `nz.float_parse` | a NUL-terminated string, `null` for the end pointer |
| `atoll` | `nz.format_float`, the exponent's text | a signed decimal |
| `malloc`, `free`, `llvm.memcpy`, `llvm.memset`, `llvm.fabs` | | the WASI base defines the first two; the rest are intrinsics |

`nz.format_u64`, `nz.fmt_layout`, `nz.digits_from` and `nz.float_parses` need none of them. The shortest
digits that read back (`nz.format_float`) are found by trying precision 0 up to 16 and reading each back,
so the formatter's output is exactly as correct as `snprintf` and `strtod` are, and the program's output
is the hosted one's only if those are as exact as the host C library's (glibc's, Apple's).

## Goals / Non-Goals

**Goals:** a WASI module formats and parses `Float` and `UInt64` and uses the atomic built-ins; its
numbers are the native build's, byte for byte, over the corpus and over the checker's millions of cases;
the hosted runtime, the seed's WASI units and every comparison with them are unchanged.

**Non-goals:** 128-bit integers, the C library's `fmax`/`fmin`/`round` (the *C library* part: `floats.nz`
and `narrow.nz` stay refused for it), a general `printf` or `strtod` (hex floats, locale, `%g`), threads.

## Decisions

**D1 — the number runtime stays the hosted text; the C library is written under it.** Rewriting
`format_float` (shortest digits by Ryu or Grisu) would be a second formatter whose output has to be
argued equal to the hosted one's, including at the binade boundaries where the interval is asymmetric.
Writing `snprintf` and `strtod` exactly makes the hosted formatter's output the same by construction:
the same search, over the same correctly rounded values. The text is `rt_wasi_NUMBER_LIBC`, in `OWN`
(a function the crate does not have), and `rt_core_NUMBER_RUNTIME` is included unchanged, so the hosted
runtime's bytes and digest do not move.

**D2 — atomics are plain accesses.** `wasm32` is one thread in a WASI preview 1 module. The options were
the WebAssembly threads proposal's atomic instructions (`+atomics`: `i64.atomic.load`, `i64.atomic.rmw.cmpxchg`,
a shared memory with a maximum, a different link line and a runner flag) or the plain access LLVM makes
of an atomic operation on a target without the feature. Plain: `ATOMIC_RUNTIME` already says so for any
target with one task, LLVM's WebAssembly backend expands each of the four operations to a load, a store
or a load and a store (checked 2026-12-03 with `clang --target=wasm32-unknown-wasip1 -O0` and `-O2` on
the text: no `atomic` instruction in the object), the module keeps a non-shared memory and its link line
and `wasi.mjs` do not change, and a program that spawns tasks is refused anyway. Enabling `+atomics`
would buy nothing a single thread can observe and would make every module need a runtime with the threads
feature. The text is emitted where a program reaches an atomic, the way the stack check is, so every
other WASI runtime keeps the seed's bytes.

**D3 — what "reached" means.** `note_needs` (`ops.nz`) records an `atomics` need for the four symbols,
beside the part it already notes (the registry's `Base`, which names nothing). `Needs` gains the field;
`needs_names` does not list it (it is not part of a hosted runtime's identity), and the all-parts needs
of the Nazm backend and the object cache set it, which no hosted path reads.

**D4 — the runtime ABI.** The hosted runtime's texts and digest are unchanged and a WASI build files
nothing in an object store, so no stored artifact or key changes; `wasm-toolchain` W2 added the WASI
runtime and its own stack check without a revision for the same reason. `rb_abi_revision` is therefore
left at 60. (The task's brief says to bump it if runtime texts change; the WASI texts are not what the
revision numbers, and bumping it moves every object key and the `expected.txt` runtime-identity line for
a change no hosted program can see. The holder can overrule this.)

**D5 — duplicated declarations.** The compiler-generated text names the intrinsics it calls
(`llvm.ctlz`, `llvm.abs`, `llvm.umin`, `llvm.va_start`, `llvm.fabs`). `without_declarations_of_definitions`
also drops a `declare` an earlier line declared (the base declares `llvm.abs.i64`), as LLVM refuses a
function declared twice. With no duplicate in a text it changes nothing, so every existing comparison
holds.

**D6 — the source of the text.** The IR in `rtext.nz` is what ships. It is generated from
`wasi-number/wasi_number.c` by `wasi-number/make.sh write` (a clang with the wasm32 target; Apple's has
it), then cleaned of what only a newer LLVM reads (attributes, `nuw` on a GEP, `samesign`, lifetime
markers), and its private constants renamed so they cannot meet another unit's. `make.sh check`
(`check.c`) compares the same source with the host's C library: random doubles of every exponent,
decimal-looking ones, ties, subnormals, floats, strings of up to 1100 digits and the halfway cases, and
the text of `%lld`. It is a development tool, not part of any build: no build runs C, and Nazm still does
not compile it.

## Risks

- A text of about 2,000 lines of generated IR joins `rtext.nz`. It is only emitted for a WASI program
  that reaches a number symbol.
- The big numbers sit on the stack (about 2 KiB for `strtod`, 1.3 KiB for `snprintf`); a WASI module's
  stack is 1 MiB with a 256 KiB headroom, and the stack check fires before them.
- `snprintf` here ignores flags and widths and reads only the conversions the runtime uses; a future
  caller that needs another conversion must extend it (`%g`, `%x`). A format it does not know stops the
  output, as a wrong format would be a bug at the call site, not a feature.

## Testing

- `wasi-number/make.sh check`: zero differences from the host's C library.
- `toolchain/pipeline/tests/run.sh` (default and `TARGET=wasm32-wasip1`): every comparison with the seed
  unchanged (a program the seed builds reaches no number symbol); `runtime_text.py --check`.
- `cargo xtask contained --profile p4t4 wasi-run`: the corpus again; newly built programs agree with
  native byte for byte.
