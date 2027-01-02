# Known limitations

One list, kept current, of what Nazm does **not** do or does only partly — the v1 foundation and
everything N49–N74 added to it, as audited in N75, and kept current through the 1.0 draft (Gate 1,
2026-10-07; the 0.9.0 preview, 2026-10-12; 0.10.0, 2026-10-15; 0.11.0, 2026-11-28; 0.12.0, 2026-12-13; 0.13.0, 2026-12-29; 0.13.1, 2026-12-30; 0.13.2, 2026-12-31). What 1.0 will promise about what is here is
`stability.md`. Each line names the
capability-matrix area that owns it (`capability-matrix.md`), where the evidence and the status
live; this file adds nothing a reader could not find there, and exists so nothing material is
found only by reading all of it.

## Language

- A closure may not capture a value that can hold a function value behind a counted handle — a
  `Vec[fn(…) -> R]`, a `Vec` of records or enums with a function field, or a record or enum holding
  one (`N0616`, Gate 1-C1). It is decided by type where the closure is written, so it also refuses
  a closure that would never have closed a cycle, such as one that only reads a vector of
  handlers; pass the vector as an argument instead (area 4). *Narrowed from a defect:* Gate 1
  found that such a closure, stored into the `Vec` it captured, was never reclaimed; the refusal
  closes that route and no collector was added.
- Mutable parameters (`N0311`) are not in 1.0, and are refused; loop labels exist since 0.14 (`spec.md`, *Loop
  labels*). `loop` and a `return` without a value exist. *Narrowed in Gate 2:* floating point and integers other than
  the 64-bit `Int` exist (`spec.md`, *Numbers*). *Narrowed in R1a:* `for x in e` and `for x in a..b`
  exist (`spec.md`, *`for` loops*); a `for` of any other shape is still refused by name.
- Patterns (R1a, stable since 0.10.0; guards since R1, 5b.17): no range, record or `@` patterns, no `..`
  in a payload.
- Warnings (R1b, L15, stable since 0.10.0): `nazm check`, `nazm build` and the language
  service report them; `nazm run` and `nazm test` do not. A module that warns is checked again on
  every run rather than reused from the check cache. A use of a `@deprecated` item still draws no
  warning (`N0620` stays reserved): that needs deprecation carried in a module's interface.
- Interpolation (R1a, stable since 0.10.0): a hole stays on one line; a format is
  alignment, width in bytes and a float's precision — no fill character, no zero padding, no
  hexadecimal (`@std/fmt` has `fmt_int_zero` and `fmt_hex`); a hole's own parse errors are one
  `N0006` at its braces rather than the parser's own diagnostic.
- Multi-line and raw strings (R1a, stable since 0.10.0): an escape refused inside a
  multi-line string is reported at its opening delimiter rather than at the escape; the compiler
  written in Nazm does not read either form until R2.
- Constant tables (R1a, stable since 0.10.0): every use of an aggregate constant builds
  it where it is used, so indexing a large table in a loop builds the table each time — a
  read-only table in the binary is an optimisation not yet made; an imported constant is not an
  array's length in a type declaration (field types are resolved before imports' constants are
  known); a constant's parts are not calls, so a table of function values is not a constant.
- Derived ordering and hashing (R1a, stable since 0.10.0): no `T: Ordered` requirement on
  a type parameter until `@std/ordmap` (S3); no customised `<`; inside a generic body `Pair[T]` does
  not derive `Hash`, only a concrete type does; a record holding a type with a written `Hash` impl
  needs its own impl, which a generic type has through an impl of the generic type (L11b) and a
  tuple cannot have.
- `defer` (R1b, stable since 0.10.0) runs on the ways a block is left, not on a failure
  that stops the program — there is no unwinding.
- Impls of generic types (R1b, stable since 0.10.0) are for a generic record or enum
  applied to exactly the impl's parameters: no impl for one instance (`Pair[Int, Str]`), none for
  `Vec[T]` or the other built-in generic types, and no specialisation.
- Tuples (R1a, stable since 0.10.0): two to eight elements, no unit type `()`, no tuple
  structs.
- `Box[T]` and `Chain[T]` (R1a, stable since 0.10.0; the sequence was `List[T]` until R1.5)
  compare by what they hold (L6) but have no order or derived hash, and do not cross into a task (`N0321`); a `Chain` is built
  only from a `Vec` (`chain_from_vec`) or empty — there is no functional push, by design, since one
  would copy.
- `Cell[T]` (R1b, stable since 0.10.0) has no equality and does not cross into a task, as
  a `Vec` does not; there is no swap or update-in-place, only `cell_get` and `cell_set`.
- Arrays (Gate 2) hold plain data only — numbers, `Bool`s, and records, enums and arrays of them —
  at most 64 KiB, and do not cross the C boundary; there are no slices or views of an array, no
  iteration form beyond `while`, and a method call on an element is written `(xs[i]).m()` —
  as is completion after an element whose index is a name: at a hole, `xs[i].` reads as type
  arguments, as every `name[…]` did before Gate 2.
  Constants (Gate 2) are module-private (`pub const` is refused) and are computed from literals,
  other constants, operators and numeric conversions only.
- Bytes and text (Gate 2): a `Bytes` does not cross into a task or the C boundary yet, and
  there is no view of an array or a `Str` as `Bytes` without a copy (`bytes_from_str`). `Text` has
  no grapheme, normalisation, case-mapping or locale operations, and `Text(s)` validates every
  time — nothing remembers that a `Str` was checked.
- Numbers (Gate 2): nothing converts implicitly — every mixed operation is written with a
  conversion — and a local has no type annotation, so a typed constant is written `UInt8(250)`.
  The C library's `float_sin` and its kin are as accurate as the host's library and may differ
  in the last place between hosts. There is no `Int64` alias, no 128-bit integer, no decimal
  floating point, no access to floating-point flags or rounding modes, and no SIMD vector type in
  the language. The EVM target refuses every number but `Int`; an accelerator kernel computes in one
  type, `Int`, `Float32` or `Float64`, never two (Gate 3).
- Attributes (Gate 2): a closed vocabulary — `@cfg`, `@test`, `@bench`, `@fuzz`, `@deprecated` —
  written only before a top-level declaration, not before a method inside an `impl` or a
  `trait`. `@deprecated` is metadata-only (G2-C1): `nazm doc` publishes it on a `pub` function,
  `struct` or `enum`, and no diagnostic reports a use — compiler warnings are not part of 1.0. `@cfg(feature = …)` holds for nothing until a package can enable a feature.
- Package features (Gate 2): additive only — no way to switch a dependency's `default` off;
  `--features` reaches the root package alone; the lockfile records the manifests' sets, not a
  command's `--features`.
- Tests (Gate 2): a test or fuzz target answers `Result[Int, Str]` and takes only capabilities
  (and a fuzz target its inputs); each test is built separately, so a module of many tests builds
  many times. A fuzz target's inputs are of the types `docs/user/spec.md` lists: no generic record,
  none another file declares, no function or channel, no 128-bit integer. They are a fixed sequence, with
  no coverage feedback. The smallest input found is not always the smallest there is: the search
  stops after 1,000 runs of a build, or 60 of the interpreter. A run that does not end is stopped after
  20 seconds only while an input is made smaller or run again. `nazm bench` takes one measurement of a fixed count, with no
  warm-up or statistics. Tests run for the host's configuration only.

- Trait objects (0.14; `spec.md`, *Trait objects*): made only where written, never from a type parameter; one trait each; a
  type holding a list, cell or map of trait objects cannot itself be made one; no equality, no crossing into a task, and no
  use as a `T` of a `[T: Trait]`. Each is a closure for every method of the trait, so making one of a trait with
  many methods costs as many allocations; one table a type is a later improvement.
- Generic traits (0.14; `spec.md`, *Generic traits*): a trait's parameter requires nothing; an impl is in the module of the
  trait or of the type, never of an argument; and no impl settles a type parameter, so where the arguments and the wanted type do not, it is written, `made[Str, Point](p)`.
- Associated types (0.14; `spec.md`, *Associated types*): one requires nothing, so a generic function can only move an `S.Item`,
  hand it to a function it was given, or return it; a record's fields cannot name one; no default. `for` over a source calls
  `next`, which performs no effect, so a source cannot read a file as it goes; no adapters (`map`, `zip`) are provided yet.
- Traits and methods (N78) are nominal: no
  associated constants, generic methods or supertraits; one bound per type parameter; an impl is usable where its
  module is the caller's or one it imports directly. A check against a persisted interface alone,
  without the module's source, cannot use its traits (a cached check can: N107 checked it). *Narrowed in N78:* until then, no traits or methods. Function values and
  closures exist since N50, and effect parameters since N51 — one per function, named only in
  function types (`N0388`), with effect subsumption only where a function value is passed or
  returned (N79); a closure captures by copy, except a `let mut` binding, which it shares
  (R1b), and never one whose type can hold a function value (`N0386`); no attenuation beyond `OutCap` (N79) and no revocation
  (`architecture.md` §7.53); a field of function type is called by
  binding it first; no function value crosses into a task (`N0321`); a path that went through a
  function value carries what every function value of its type may return, and a call through a
  trait bound what every impl of that method may (N80). *Narrowed in N50 and N80.*
- A module's persisted resolution (N77, `nazm.resolved/1`) holds its names, not its types:
  `nazm build` and `nazm run` still check every module — a warm build reuses objects, not checks —
  and only `nazm check` and `nazm references` read it (area 2). A trait is re-exported under its own
  name only, and `pub use "PATH" as m;` is refused. *Narrowed in N77:* until then, nothing a check
  decided about a body outlived the process. *Narrowed in N103:* a module may re-export a name, and
  under another name.
- The standard library is the 1.0 draft (N84), to be stable within 1.x from 1.0, but has no networking, no
  cryptography and no floating point; `@std/map` inserts in linear time (a sorted array), and
  channel helpers exist for `Int` and `Str` only, since a channel cannot carry a type parameter
  (area 16).
- A standard module's functions keep their module's name (`text_split`), qualified or not:
  `use "@std/text" as t;` gives `t::text_split`, not `t::split` (areas 2, 16). *Narrowed in N49,
  which added qualified names.*
- `\xHH` stops at `\x7F`; a lone byte above 127 needs `str_from_byte`. `\u{…}` (N76) spells a
  scalar value's UTF-8 bytes, so every valid UTF-8 literal is writable in ASCII (area 1).
  *Narrowed in N49, which added escapes, and N76, which added `\u{…}`.*
- Parsing is incremental only inside the language service, for an open document's own text, per
  top-level item: an edit reparses its whole item, one that leaves a delimiter open reparses to the
  end of the file, imported files and every other command parse in full. Recovery reaches list
  members, not a lone operand (`1 + * 2` costs its statement); a declaration or body that needed
  recovery is absent from the abstract tree by design (area 1). *Narrowed in N76:* until then,
  whole-file parsing only, and recovery only at statements.
- Native recursion is bounded by the thread's stack, not by the language: `N0408` arrives before
  the stack is exhausted only while the non-recursive calls between two checks fit the quarter
  kept as headroom; no tail-call optimisation; the depth at which it arrives depends on the
  backend and the optimisation level (areas 11, 12). *Narrowed in N49, which compiles recursion.*
- Allocation is tracked per site, not per byte: `nazm explain-cost` reports each allocation,
  retain, block, channel, foreign and task site with a count per call that is `at-most-once` or
  `unknown` (a loop), and `embedded` refuses an `unknown` allocation; there is no byte bound, no
  whole-program count, and recursion is seen only through its calls' sites (areas 4, 18).
  *Narrowed in N52.*
- Contracts run on one chain backend, the EVM, verified against one reference EVM (py-evm), with a
  loose gas bound and none for loops; an asset is a declared conserved quantity checked per
  transaction, not a linear type; no events, external calls or signers beyond `caller` (area 34).
  WebAssembly contracts (N71) run under the reference host only; no chain's host interface is bound.
  Account-oriented (sBPF) contracts have signer analysis and metadata only: no sBPF toolchain or
  validator exists here, so none is built or run (N72).
  *Narrowed in N69, N70 and N71:* until then, no contract model, then no backend.
- Layout specialisation is one opt-in layout: `--layout soa` lays out every `Vec` of a record of
  `Int`s and `Bool`s one array per field, whether or not its loops gain — it is 2× slower for a loop
  reading every field; the compiler does not choose; LLVM only (area 4). *Narrowed in N68:* until
  then, every element was laid out whole.
- Accelerators are one command over two providers: `nazm accel` maps a pure `(T) -> T` function,
  or zips a `(T, T) -> T` one over two inputs — `T` an `Int`, or since Gate 3 a `Float32` or
  `Float64` — through macOS's OpenCL on Apple's GPU or the CPU provider (the same kernel compiled as
  C on a thread pool), and folds the results (`add`, `min`, `max`) on the host in index order; no
  kernels in the language, no other GPU vendor or API (Metal, CUDA, ROCm and SPIR-V named future
  providers; Metal and SPIR-V BLOCKED here for want of a toolchain), no device-side reduction, no
  layout specialisation; a light workload is slower than a native CPU loop once transfers are
  counted (area 21). A float kernel calls only `float_sqrt` and `float_abs`; Apple's GPU has no
  `Float64` (`cl_khr_fp64`), so such a kernel runs on the CPU provider; a device that flushes
  subnormal `Float32`s would differ from the interpreter there, and the check reports it. The CPU
  provider's GPU cross-check is a second oracle, not a proof. *Narrowed in Gate 3:* until then, one
  provider and `Int` only; *in N88:* maps of one sequence only; *in N67:* no GPU path.
- Vectorisation is one idiom: the counted `Ints` summation loop, replaced by `ints_sum_from` in native
  builds at every `--opt-level`, on both backends (until Q1 this line said `2` and above, which the
  code never did), and only when nothing between the counter's `= 0` and the loop can write the
  counter (Q1-B-01); no element-wise maps, no vector types, baseline target
  features only, and a fallback 1.33× slower than the scalar loop when elements exceed 2^56
  (area 28). *Narrowed in N66:* until then, checked arithmetic kept every loop scalar.
- No JIT: an in-process JIT needs `unsafe` code, which the workspace forbids; the interactive tier
  is the interpreter. Comptime is a command, not a language construct; nothing is hot-reloaded —
  `nazm reload-check` states the rule a reloader would follow (area 12). *Narrowed in N65:* until
  then, no REPL, comptime or reload rule existed.
- The mobile targets (Gate 3) are libraries and programs over the C ABI, not apps: Android's are
  run only as static Bionic executables on an aarch64 Linux kernel — never on an Android device or
  emulator — and iOS's only linked, never run, until a simulator runtime is installed; no UI
  framework, no Java, Kotlin or Swift bindings, no `.xcframework`. The desktop example is one Cocoa
  window on this host; a Nazm GUI framework is not v1's.
- WebAssembly with WASI (`wasm32-wasip1`, Gate 3) is preview 1 on one thread: no tasks, channels
  or sockets (refused by name), no directory listing, an empty environment, permission bits
  reported as `0o644`, and a heap that is a bump arena never returned — a long-running module's
  memory only grows. Also no C, no atomics, no 128-bit integers, and no Float printing yet: the
  number formatters such as `nz.format_float` are missing from the WASI runtime, so the 16 corpus
  programs that print a float are refused by name. The module's stack is 1 MiB, so a recursion
  that a native 8 MiB stack survives ends with `N0408` (`fail_defer`); Node needs a larger
  stack of its own, which `nazm run` provides. Evidence: built by the Nazm toolchain (stage 3),
  linked by `wasm-ld` (LLD 19 contained, LLD 22 on macOS), run under wasmtime 51 or Node's
  `node:wasi` (Node 20 contained, Node 24 on macOS); 69 of 69 comparable corpus programs agree
  with native byte for byte, 0 differ, 31 are refused by name. Windows is not exercised through
  the driver, nor Linux through `nazm run`; the frozen Rust `nazm` still requires `--objects`.
- WebAssembly is the freestanding subset only: no heap, so strings built at run time, sequences,
  channels, tasks and closures are refused; imports are `nazm_host.write` and `.report` alone, no
  WASI; only `nazm_main` is exported; verified on Node's engine only, linked by `wasm-ld` outside
  this host (area 33). *Narrowed in N64:* until then, no WebAssembly target.
- Real-time bounds cover an analysable subset only: a loop is bounded only in the one counted
  form (`realtime`'s `bounded-loops`), a stack bound exists only for a board image without a call
  cycle or a call through a value, and no execution time, latency or jitter is bounded — `wcet` is
  always `null` (area 18). *Narrowed in N63:* until then, no loop or stack bound was stated.
- On a board, `float_round`, `float_min` and `float_max` call the C library, which a board has not
  got: a build that reaches them is refused by name; `float_sqrt`, `float_abs`, `float_floor`,
  `float_ceil` and `float_trunc` are instructions (Gate 3). The domain workloads round and clamp by
  comparison.
- The storage engine (Gate 3) is a reference application, not a database: sixteen fixed pages of
  `Int` keys and values, a redo log of whole page images, one process by a lock file a crash leaves
  (`recover` breaks it) rather than `flock`, no mmap or direct I/O, no compaction of a full page.
  Its crash test stops a process with a write torn, as a power cut would leave the file; the
  operating system's cache survives a process, so the test cannot observe a missing `fsync`.
  The distributed foundation is a library contract and two processes: no consensus, replication,
  membership or partition tolerance, no TLS; idempotency is the receiver's record of keys, which
  `@std/dist` leaves to it.
- The domain profiles (Gate 3) are compositions of rules, and their workloads run on emulators with
  simulated sensors: no certification, qualification or regulatory approval, no hardware, no CAN
  — the automotive frame is text over a UART.
- A board's tasks are run to completion, one at a time, by priority (Gate 3, `@task`): no task
  preempts another, a missed deadline is detected — a task released again before it ran, `N0414` —
  never prevented, and no task's execution time is known; verified on emulators only.

## Checks of C code

- `nazm build --sanitize` (0.14, new) finds memory faults, races and undefined behaviour of linked C only where that C was compiled
  for it, only on macOS and Linux, and only in what a run does. Nazm's runtime is run under `address` and `thread` with every program of the
  compatibility and scheduler suites; the scheduler's pool, which changes stacks itself, is not, since those checks need a
  system thread for each task (`spec.md`, *Checks while a program runs*).

## Effects, authority and information flow

- Capabilities are coarse: an `IoCap` authorises every file alike, and the one narrower kind is
  `OutCap`, the standard streams. No per-file or per-directory kind exists, and revocation is
  outside the model by design (area 6). *Narrowed in N79.* *Narrowed in 0.14:* `--sandbox` has the operating system
  hold the whole program to `main`'s capabilities, and `--allow-read`, `--allow-write`, `--allow-port` and `--allow-run`
  narrow them to folders, ports and programs (`spec.md`, *What the system enforces*). Off unless asked for, and new.
  Not held: which host is reached (the systems limit ports, not names), time, memory and processor use; on Windows
  neither ports nor single programs; on Linux, a file's being there and its size can still be asked, and a program is
  allowed by every name its file has (many system commands can be one file).
- An undeclared function in another module is assumed to have every effect, `{ io, spawn }`: its
  interface publishes no set. That is an effect assumption and grants nothing — since N104 no
  function inherits authority — but it makes such a call count against a caller's declared set
  (area 5). *Narrowed in N104:* the authority bridge is gone.
- The core's scope, as N107 audited it (`audit-n107.md`): effects are the compiler's three (`io`, `spawn`,
  `foreign`), with no handlers and no user-defined effects, and **pure is not total** — a pure function may diverge;
  capabilities are static, coarse and shareable — nothing checks them at run time, none is revoked,
  and none is linear; information flow is explicit data flow only, never non-interference. Each
  absent construct is refused by name.
- Effect subsumption applies where a function value is passed or returned, not inside another
  type: a `Vec[fn() -> Int]` is not a `Vec[fn() -> Int ! { io }]` (area 5).
- Provenance has three sink classes (`path`, `output`, `file-data`) solved through helpers,
  closures and modules, and one language restriction (`N0372`, the path); the rest is profile
  policy, checked by the same engine. Declassification is `str_vouch` under a `VouchCap`, recorded.
  A container is precise by **type**, not by handle or index: one write of a file's contents into
  any `Strs` reaches every `Strs` read, and a container in generic code reaches every cell. Records
  and variants are precise by field only within a body. Implicit flow is not tracked (area 7).
  *Narrowed in N52 and N80.*

## Native code

- Nine targets, no others: five hosted — `aarch64`/`x86_64` × macOS/Linux, and `x86_64` Windows
  with MinGW-w64's toolchain (Gate 3) — and four freestanding, below, two of them 32-bit (wasm32
  and, since Gate 3, a Cortex-M3 board, with no floating point and no 64-bit device access); no
  32-bit hosted target and no CPU-feature selection; the Cortex-M board has no heap in 1.0 (the
  arena's runtime is a 64-bit board's); a program for another of macOS, Linux and Windows is linked with LLD and a kit
  (0.14, `openspec/changes/cross-build`), which the archives carry, and without one is built to
  objects (`--objects`) for its own toolchain; so linked, no `--debug`, `--release` or `--shared`, no TLS but for
  Windows, and on Linux glibc 2.28 or later, 2.29 for a program that starts others; `x86_64-unknown-linux-gnu` has run only under emulation (Rosetta amd64 in a Linux container), never on an x86_64 Linux machine,
  Windows is run-verified on one Windows 10 host (the differential set, `scripts/windows-host.sh`)
  and under Wine (files, sockets, processes and arguments only there), no DLL is built, and
  the MSVC environment and Windows ARM64 are refused — and Cranelift builds no freestanding or
  WebAssembly target (area 33). 32-bit hosted and big-endian targets are non-goals, each with its
  reason in `nazm inspect`'s support matrix (N95). An LLVM object's CPU is the C compiler driver's
  default for its triple, recorded, not selectable.
  *Narrowed in N57, N95 and Gate 3:* until N57, the host only.
- A build generates its runtime unless given `--runtime DIR` (N82): the artifact is the way to build
  a runtime once and check what is linked, not yet the default. The runtime is LLVM text, not Rust,
  and has no allocator of its own (area 13).
- Both native backends translate one instruction-level LIR (N105): every failure, guard, offset,
  runtime call and retain or release is decided once, in `nazm-lir`. LIR's interpreter — the oracle
  they are held to — runs the sequential subset only: a program with tasks, channels, a foreign call
  or the clock is refused by it, and there the backends are held by their agreement and by the
  memory and concurrency suites. *Narrowed in N105:* until then each backend translated MIR's
  operations itself, their agreement rested on differential testing alone, and LLVM laid its own
  aggregates out (area 10).
- Two boards, both emulated and neither run on hardware: `aarch64-unknown-none` and (N86)
  `riscv64gc-unknown-none-elf`, each on its QEMU `virt` machine: objects and `link.ld`, linked by
  `ld.lld` outside this host; RISC-V is built only where `clang` has a RISC-V code generator (not
  Apple's — the `nazm-qemu:n86` image's), refused by name elsewhere. Since Gate 3D a board may be
  described by a manifest (`--board`), with sequentially consistent atomics and statics, sections,
  interrupts — a GICv2 and its timer on AArch64, an NVIC and SysTick on the Cortex-M3 — and none on RISC-V (refused by name), a bump
  arena that is never returned to, and a failure hook — every one verified under QEMU, none on
  hardware; there is no `@std` for a board yet, no weaker memory ordering, no nested interrupts
  and no interrupt priorities. `.bss` is zero because QEMU's loaded memory is, which a hardware
  loader need not do; a board program that reaches input and output, tasks, channels, number
  formatting or the C library is refused, and allocation without a `[heap]`; Cranelift builds no
  board (areas 18, 33).
  *Narrowed in N86:* until then, one board and 32-bit device registers only; *in N62:* no target
  without an operating system.
- Cranelift keeps every non-scalar local in a stack slot; its loops are slower than LLVM's
  (area 12, `performance.md`).
- Both backends still need clang for the runtime's LLVM text and the C compiler driver for the
  link; `nazm inspect` names both (areas 11, 12). The LLVM emitter promotes only scalar temporaries
  within one block; other locals keep a slot at `-O0` (N59).
- Debug information: functions, lines, lexical scopes and variables of every type under LLVM (0.14: structs, enums, tuples,
  `Vec`, `Box`, number types; before it `Int`, `Bool` and `Str` alone); functions and lines under Cranelift, which describes
  no variables. Live sessions run with lldb on macOS and gdb on Linux. A text shows more than it holds, since it does not end in a zero:
  `len` says how much is its own. A `Chan`, a map, a closure and a `Vec` of records kept field by field are a name and an address.
  No debug adapter (DAP). `nazm profile --sample` and `--heap` (0.14) take samples on
  macOS and Linux and not on Windows, and not what C allocates for itself; there is no timeline and no event trace (area 27).
  `nazm build --tasks-on-signal` (0.14) lists a running program's tasks and
  `--crash-reports` writes what is left of a crash on macOS and Linux, not on Windows.
  *Narrowed in N58 and N91.*
- A failure on a hosted target under LLVM unwinds (performance leadership 4.2, §7.115), and the
  unwind lands once in every frame that owns something, each landing starting a new forced unwind:
  a failure through deep recursion is slower than the failure bit was — a stack exhausted 196,098
  frames deep at `-O2`, each frame owning a string and a `defer`, fails in 2.26 s against 8.9 ms
  (macOS arm64). The path that does not fail is the faster one. Windows unwinds only once verified
  under Wine; until then it, WebAssembly, WASI, the boards and Cranelift keep the bit.

## FFI

- A practical C ABI subset (N85, area 17): `Int`, `Bool`, a `Str` argument borrowed and a `Str`
  result copied, opaque handles, C-layout structs by borrowed `const` pointer, `Option` results for
  null, `c_errno()`, exports as callbacks, static and shared libraries. Not crossing, each refused by
  name: floating point, integers other than `int64_t`, variadics, by-value structs and struct
  results, unions, arrays, bit-fields, closures as callbacks, out-buffers C writes into, `dlopen`,
  ABIs other than `"C"`. C is trusted entirely once called — a handle used after C freed it is C's
  undefined behaviour; `errno` is per thread, so a pool task that blocks between a call and
  `c_errno()` may read another task's; `nazm run --interpret` cannot call C (a compiled `nazm run`
can, since R1.5 D11, from the system's libraries); one Nazm library per C program,
  since each carries a runtime. Shared libraries are linked and run on macOS; Linux's link is the
  same `-shared` command, not run here. *Narrowed in N85:* until then, no handles, structs, string
  results, callbacks, `errno` or shared libraries; *in N55:* import only and no strings.

## Runtime and concurrency

- A native program's tasks run on a bounded pool of workers by default (N83, the default since
  N106), a started task on one worker for life; an idle worker steals tasks that have never run, and
  where a monitor preempts (macOS and Windows, with more than one worker) a task that computes while
  others wait, or are due to wake, is interrupted in its own code, seldom when it spends its time in the runtime's (a loop that only
  reads the clock) — elsewhere a task that computes without waiting holds its
  worker, and a task's stack is fixed (`NAZM_TASK_STACK`, 256 KiB). A program that calls C runs a
  thread per task unless `NAZM_SCHEDULER=pool`, because nothing hands a blocking foreign call off
  its worker. The interpreter keeps a thread per task. *Narrowed in
  N106:* until then one OS thread per task by default, and the pool verified on macOS only. No detached tasks; deadlock is possible, and detected only when every task waits (`N0417`, 0.13.2)
  (areas 14, 15). *Narrowed in N54:* select over typed channels, a select deadline under
  a `TimeCap`, and cancellation by closing a channel a task selects on exist; nothing is cancelled
  on a sibling's failure, and nothing selects over sends or over the `Int` channel. Where a task is
  a thread — the interpreter, a program that calls C, or
  `NAZM_SCHEDULER=threads` — the tasks alive at once are bounded by the host's thread limit — a
  container's process ceiling counts every thread — and a `spawn` the host refuses is `N0404`, not a
  wait.
- A channel carries one element type, and only one that may cross into a task — `Int`, `Bool`,
  `Str`, channels, and records and enums of those — or be given to one (`N0390`); no unbounded channel, no channel of
  closures (area 14). *Narrowed in N53:* until then, `Int` only.
  *Narrowed in N54:* `select` exists for `Chan[T]` (lowest ready index; receives only).
- Moving into a task (0.14; `spec.md`, *Moving into a task*): only a local bound by a `let` is given, so a task cannot
  give on what it took as a parameter, or a part of it: send it work through a channel, and what it receives and pops into a
  local it may give on. A `Box`, a `Chain`, a `Cell` and a function value are never given. Whether another name holds the storage is found when
  the program runs (`N0421`), not when it is checked, and an alias that is no longer used still counts until its block ends.
  In a program that gives a type away, the compiler keeps every reference to a value of that type
  to the end of its scope, where it would else drop some early or not count them: lists of it cost a little more there.
  `select` has no case that gives: `sel_send` copies, so it is refused for such a channel.
- Files and handles (Gate 2): an `OsHandle` is closed by `os_close` or when the process ends,
  not when its last copy goes; reading a file holds the task's worker on the pool until the disk
  answers (since 0.14 a named pipe, a device, a lock and a child's end do not: such a wait takes a thread of its
  own while it lasts); a task killed while it waits for one of those ends only when the system answers;
  listing one directory handle from two tasks at once is serialised by the handle table's lock. The native side is verified on
  macOS (aarch64) on the host and on Linux in the contained run; x86-64 macOS's `$INODE64` symbols
  are written but unverified. No memory mapping, symbolic-link creation or file times other than
  the modification time; `dir_list` reads a whole directory into memory. *Narrowed in R1d:* a
  path's own facts (`os_lstat`), permissions, canonical paths, temporary directories and advisory
  whole-file locks exist (`spec.md`, *The platform, further*); nothing removes a tree, since the names a directory lists are `file`-origin (`N0372`);
  the Windows forms are compiled and not executed, and on WASI permissions, canonical paths and
  locks answer `ENOSYS`.
- Networking (Gate 2): TCP and UDP over literal IPv4 and bracketed IPv6 addresses; no TLS, no
  Unix-domain sockets, no multicast or broadcast, no socket options beyond the deadline and
  address reuse, and no polling of many sockets from one task (a task per socket is the shape).
  Every resolver failure is `NotFound`. The interpreter notices a close of a socket a task is receiving datagrams on within
  20 ms rather than at once. The reactor is verified on macOS (kqueue) on the host and on Linux
  (epoll) in the contained run; x86-64 Linux's packed `epoll_event` is written but runs only where
  the contained run is x86-64.
- Process and environment (Gate 2): no signal handling — a program cannot watch for `SIGINT` or
  `SIGTERM` — and a native program that has started a child ignores `SIGPIPE` from then on.
  The environment is read, never set.
  *Narrowed in R1d:* a child may be given a directory, an environment (ordered by name), a new
  process group and a null standard input, waited for with a bound, and signalled with its group
  (`spec.md`, *The platform, further*); a bounded wait looks again every 10 ms at most rather than
  being woken. The interpreter cannot ask a child's peak memory without C and answers `ENOSYS`, and
  signals a group through the system's `kill`, so a refusal there is `EPERM` when `kill` says so and
  `ESRCH` otherwise. On Android (API level 30) a child cannot be given a directory (`ENOSYS`); on
  Windows a group is its leader alone. A child's standard output and errors are still pipes.
- Logging (Gate 2): `@std/log` writes records to standard error only; there is no
  `runtime_stats()` built-in, and no trace context carried between tasks (`task_id()` and `task_self()`
  exist since 0.12.0, *Supervision*, but `@std/log` does not write them).
- Supervision (0.12.0, `spec.md`, *Supervision*; `@std/supervise` is a preview, outside `API-1.0`):
  - **A kill is cooperative.** `task_kill` takes effect at the task's next wait or `task_cancelled()`;
    a task that computes without waiting is not stopped, and a supervisor's shutdown waits for it
    (`sv.cancel_at_every_wait` holds the waits that are observed). Not observed: a child process's
    exit (`os_wait`), a read of standard input or of a file, and a wait in C. A pool task in one of
    those stays there until the system answers.
  - **A deadlock among some of the tasks is named, not ended, and not always.** `N0417` ends a program
    whose every task and `main` wait with nothing to wake them. Tasks that wait on each other while others
    run still wait forever; the pool names them with `N0420` within about a second. It names only what is certain. Not
    named: a group whose channel is also held in a struct, a collection or a message, or by a frame that is not
    joining a scope; a wait in a select; a program that supervises or calls C; one worker, a thread per task
    (`NAZM_SCHEDULER=threads`), the interpreter; and a program with more than 4,096 tasks waiting at once.
  - **Longer fuzzing** (`nazm test --fuzz-time`, 0.14) runs on macOS and Linux only, one process for each function, one after the
    other. It learns from numbers the program compares, not yet from texts: a text it looks for is found a byte at a time where
    the program compares it so, and by chance otherwise. An input is at most 1,024 bytes. What it learned is not kept.
    What reaches no new place teaches it nothing: 256 equal items in a row look like 128 runs of two.
  - **Other orders of tasks** (`nazm test --schedules`, 0.14) are tried in the interpreter only, and not every order is tried:
    a pass is no proof. What comes from outside (sockets, files, the date, random bytes) is not decided by the seed, so a
    program that depends on it can behave differently under the same seed. With thousands of tasks waiting at once such a
    run is slow.
  - **Coverage** (`nazm test --coverage`, 0.14) is counted in the interpreter only, so a program that calls C is not measured. A
    file no case imports is not in the report. A file's own `main` is counted only where a recorded case runs it.
  - **A failure cancels no plain task.** A scope whose body fails still waits for the tasks `spawn`
    started, which may hang forever (`sv.failure_joins_plain_children`); only linked and trapped
    children are killed, by a scope left by a failure, a cancellation or a kill. Holder's answer to
    Q5, 2026-11-29.
  - A handle task's failure that nothing observed still ends the program at the scope's closing
    brace (`sv.unobserved_ends_program`); `main` is killed only through a link.
  - The Rust seed refuses the built-ins and does not carry `@std/supervise` (it is frozen at epoch
    91); the toolchain written in Nazm does, and `nazm.interface/13` is unchanged.
- The runtime is its own crate (`nazm-runtime`, N53) but still LLVM text both backends link,
  tested through a C harness; no Rust implementation, no runtime shared across programs as a
  library (area 13).

## Packages and builds

- An installed `nazm` finds its stages (`libexec/nazm/nazm-pipeline` and `nzcg`) in `NAZM_LIBEXEC`, else beside
  its own `bin/`: on Linux through `/proc/self/exe`, elsewhere through the `_` a POSIX shell sets to the command it
  runs (taken only when its file name is `nazm`), else beside the first `nazm` on `PATH`. *Narrowed in 0.12.0:*
  until then (0.11.0) only `PATH` was looked at, so `nazm` started by a full path asked for `NAZM_LIBEXEC`.
  *Corrected in 0.13.1:* on Windows `PATH` was never found, because Windows names it `Path`; up to 0.13.0 an installed
  `nazm run` or `nazm build` there needs `NAZM_LIBEXEC`. Still
  open: a Nazm program cannot ask for its own path, so on macOS and Windows a `nazm` started by a full path from
  something other than a shell (another program's `exec`, an IDE) with its `bin/` not on `PATH` still needs
  `NAZM_LIBEXEC`; the archive's `INSTALL.txt` keeps saying to put `bin/` on `PATH`.
- The Windows archive's own clang and linker (`libexec\nazm\cc`, the release after 0.13.2) are for programs Nazm builds for
  Windows: no C or C++ headers, no C++ library, no debugger, no other target, and only the usual Windows import
  libraries (`scripts/windows-cc/FILES.txt`). `NAZM_CLANG` names a fuller one. `nazm build --shared` builds no DLL.
- A local registry and four requirement forms (N56); no public registry, and a remote one
  (`nazm registry fetch`) only if it is signed, no features or pre-releases, one version per package. A registry may be signed by whoever runs it, not by a package's
  author; one signature is enough, no public log shows that everybody is given the same state, and the first `nazm lock`
  has nothing to compare it with. A project without `nazm-trust.toml` checks digests only. Only `check`, `build` and `run`
  take a registry's packages. Signatures need `ssh-keygen`, and fetching `curl`; neither is tested on Windows. A server
  that asks for a password is not supported
  (area 26). *Narrowed in N56:* until then, path dependencies only. *Narrowed in N90:* resolution
  backtracks, bounded at 10,000 candidates — past the bound it refuses saying it stopped, which is
  not a proof that no answer exists — and `nazm update` exists.
- Workspaces list each member; no patterns, no shared keys, and no registry of a member's own. `nazm check --locked` on a library
  package outside a workspace, with no registry package, does not read the lockfile
- `nazm audit` reads a local file: no database comes with `nazm` or is fetched, and the file is not signed
- Project tooling (N74): six templates, a library check, `nazm doc` from semantic definitions, a
  publish dry run; no hosted documentation, no template beyond the six (area 26).
  `nazm bindgen` translates the subset §7.86 lists and reads declarations, not the C preprocessor
  (area 17). The VS Code extension (`editors/vscode`) is in no marketplace; its session in
  an editor is run by hand, and Helix has a setup that was not run. An exported rename (N89) needs a declared workspace and is never of a library package's
  API, whose importers are other packages; the language server offers its edit only when every file
  it touches is open, and MCP neither plans it nor applies a plan (area 25). *Narrowed in N89:* until
  then, every exported rename was refused.
- Reproducibility of your programs is verified on one host. Across toolchains it is measured, not claimed: Apple
  clang 21 and clang 19 give the same program objects and a different runtime object (N73, area 32). A provenance
  record is evidence of what a build read and wrote, not a proof. `nazm attest` signs and verifies in-toto
  statements of it with OpenSSH keys the user holds — no transparency log, no keyless signing, no SLSA level claimed
  (N94). Releases up to 0.13.2 are unsigned. The next one will carry an in-toto statement for each archive, with no
  SLSA level claimed, and a script that builds its two Linux toolchains again on another machine and compares the
  bytes. It has run for 0.13.2, on one of GitHub's machines, 2027-01-01: every program and file of both archives was
  the same. That shows the archives are what the sources make with that compiler, not that the sources or the
  compiler are sound, and nobody but the project has repeated it. The macOS and Windows toolchains cannot be
  compared so, because their compiler and linker are not pinned. The compiler's bill of materials is what
  `Cargo.lock` claims; nothing checks a crate against its upstream.
- Coverage-guided fuzzing covers five targets — the front end, lowering with MIR's validator, the
  interpreter, package manifests and LIR — at 300 s each per campaign; no sanitizer, Miri or Loom run,
  no backend, FFI or registry-archive fuzzing, and the differential generator writes `Int` and
  `Bool` programs only (area 30). A minimised corpus reaches 99.3 % or more of its campaign's edges.
  *Narrowed in N73 and N93.*
- The 21 parity probes (`toolchain/conformance/parity/`) are one feature each, and a probe agreeing
  with its `.expected` is evidence about that feature, not about the language. The first-generation
  compiler written in Nazm, which the probes were first written to measure, was removed in
  December 2026 (`docs/internal/bootstrap.md`, section 5).
- Checking is slower than at N75: `nazm check compiler/emit.nz` (since removed) 107 → 166 ms in the contained
  benchmark, the steps at N76 and N80; `channels` builds 13–31 % slower (area 28, `performance.md`).
- Of the 71 measured sections of `performance.md`, 8 current claims (N80, N82–N88) have no command
  that regenerates them, and 53 are dated records of earlier trees; `bench/claims.toml` names each
  (area 28). The claims gate checks that a reproducible entry's command exists, not that its numbers
  still hold. No energy measurement: no counter is readable here without privileges. No Zig
  reference (no Zig toolchain); the Go reference is measured only where Go is installed, which the
  contained runner is not. *Narrowed in N92.*

## Profiles

- Formal evidence is a bounded model check of a small core (`docs/internal/formal-core.md`, N61): every
  program of integers, booleans, `if` and `let` up to five nodes, against the interpreter and the
  checker; and, since N97, every program of a stated bound of loops, mutation, early return and
  one recursive function (12,900 programs, fuel-bounded). No proof assistant is installed here, so
  nothing is proved; nothing beyond the bounds, and nothing about records, strings, ownership,
  effects, flows, tasks or the native backends' code (area 19).

- Contracts (N87) are `requires` and `ensures` and nothing else: no loop invariants, ranges or
  ghost state; the only proof is evaluating a call whose arguments are all literals, of a function of
  the same module; a clause is checked every time, never assumed, and costs its evaluation; the
  obligation census's `proved` entries are the whole of what is proved — every other overflow, index
  and division is checked as the program runs, which is the language's guarantee, not a proof of
  absence. Not certification (area 19).
- Twenty-two rules: Gate 3 added `no-heap` (the `kernel` and `realtime` profiles), `bounded-stack` (`realtime`), `no-float-nondeterminism` (`aerospace`), `watchdog` (`industrial`, a runtime watchdog on the scheduler's ticks, not a hardware one) and `audit` (`medical`, over a static atomic's changes, the one place a board program keeps state, and a call in the same function, not a proof the record precedes the change), and the domain profiles, compositions that certify nothing; N87 added `no-unknown-calls` (to `critical` and `cyber`), N80 `checked-paths`, N79 `explicit-authority` (the `authority` profile); N60 added `no-recursion`, `no-select` and `no-ambient-time` to N52's, N63
  `no-blocking` and `bounded-loops` (the `realtime` profile), N72 `signed-writes` (`accounts`); the
  stack rule bounds depth, not bytes, and is `unknown` through a function value; no constant-time
  rule, and a loop is bounded only in its counted form; `critical` stays a restriction set, not a
  certification; a profile costs one extra check, `embedded` a MIR lowering (+13 % on the compiler's
  source) (areas 18–20).

## Carried from Q1 (2026-10-08)

Each was found by Q1's qualification and is stated here so that no claim contradicts it; the
classification and evidence of each is in `docs/internal/security-qualification.md`, and those marked
*fix before v1* must be closed or re-decided at the final release gate.

**Native code and runtime**

- *Fixed before v1 (Q1-A1-01):* a task frame larger than the stack left to it faulted on the task's
  guard page rather than failing with `N0408`. A function whose own frame is a page or more is now
  entered through a check that the whole frame fits, made before its prologue lays the frame out.
  A chain of smaller non-recursive frames deeper than the headroom is still unmeasured (*Native
  recursion*).
- *Fixed before v1 (Q1-A1-04):* an export called from a C thread on a small stack faulted instead of
  failing with `N0408`; the stack check now budgets from the calling thread's own stack.
- *Narrowed before v1 (Q1-A1-05):* a C pointer crosses as a 64-bit word, so on the 32-bit targets
  (`wasm32-unknown-unknown`, `wasm32-wasip1`, `thumbv7m-none-eabi`) a foreign function taking a
  handle or a callback, returning a handle or a C string, or taking a C-layout record holding a
  handle is refused by name (`N0381`) rather than imported with a signature C does not have.
  Crossing pointers at the target's width there is not built.
- *Fixed before v1 (Q1-B-05):* `exit_with` with a status outside 0..255 ended with a different status
  in the interpreter, a native build and the LIR oracle. The specification now defines the status as
  `0..=255`, reported unchanged; anything else fails with `N0416` everywhere (*Ending*).
- *Fixed before v1 (Q1-B-06):* a generic instantiated through many levels of nesting got a symbol
  name that grew exponentially, and sixteen levels exceeded the linker's limits. Past 512 bytes of
  spelled type arguments an instance is named by their BLAKE3 digest; building such a program still
  takes time and memory exponential in the nesting, since every instance is generated.
- *Fixed before v1 (Q1-M-12):* native select and sleep deadlines were on the wall clock, so a step
  of it ended a wait early or never; they are on the monotonic clock now, as the interpreter's and
  `time_now_ms`'s are, and a wait on a thread naps at most 100 ms of wall clock before looking again
  — the most a wall clock stepped back delays it. A blocking built-in (`read_file`, …) holds a pool
  worker while it blocks, as a C call does (Q1-M-13).
- *Fixed (R4's finding):* Q1-M-12 left a socket's deadline (`os_set_timeout`, `tcp_connect`'s) on
  the wall clock while the timed wait it is handed measures the monotonic one, so natively a short
  deadline took the nap's 100 ms cap on a thread and never passed on a pool task. Socket deadlines
  are on the monotonic clock now, and a wait ends when the time it has left runs out.
- A `nazm build` stopped by a signal leaves its scratch directory beside the output (Q1-FI-01).

**FFI**: `RESERVED_C_SYMBOLS` lists what the runtime imports, not the runtime's own definitions
(`nazm_main`, `nazm_init`, …) (Q1-A1-11); with the opt-in pool scheduler and C, `errno` is per
thread rather than per task and C runs on a task's 256 KiB stack (Q1-A1-12).

**Checker and caches**: *fixed before v1 (Q1-M-08):* a warm check named a parameter of a module the
cache reused by position (`#1`) where a cold check named it; a definition now carries its parameters'
names from its signature, and the two checks agree whole. Checking very wide records and many impls is quadratic, and a huge identifier gives
a diagnostic of that size, with no cap on their number (Q1-B-09, Q1-B-10).

**Packages**: a path dependency may name any directory, and a symlinked `root` or `main` is
followed (imports are still held inside the canonical source root) (Q1-A2-12); lockfile digests
are enforced under `--locked` only and are not signatures (Q1-A2-13; a signed registry's are, always); writes to a local registry's
index are not locked against a concurrent publish (Q1-A2-14).

**Profiles**: `signed-writes` is syntactic — a condition on the caller that is always true,
`caller == caller || true`, satisfies it (Q1-C, informational).

**Command line**: the exit statuses were frozen in Q1-C1 (`docs/user/stability.md`): a usage error is
5, no longer 2, and user errors are 1 or 3, no longer 4 (Q1-D-06, Q1-D-07 — closed). `nazm fmt`
lays out a file that lexes but does not parse, as its documented guarantee allows (Q1-D-22).

**Fuzzing**: the `run` target counts an input still running after two seconds as a hang — a program
that blocks, which Nazm does not promise against. *Fixed before v1 (Q1-F-01):* each is now kept, as
it was, under `OUT/hangs/` for triage; until then it was counted and dropped. Q1's 36 are not
recovered: the next campaign keeps its own.

## Carried from M2-Core (2026-10-09) — closed in M2-C1

M2-Core's campaign left three catalogue entries without a verdict, each older than M2:
`n85-a-shared-library-is-an-archive` (its killer was macOS-only), `n86-clang-is-not-asked` (its
killer depended on whether the host's `clang` builds RISC-V) and
`an-inline-containment-cycle-is-not-refused` (its killer ran the checker in process, which on the
mutant never returns). M2-C1 gave each a killer that decides it in the Linux runner — the
artifact's header, a fake driver on the child's `PATH`, and `nazm check` as a bounded child — and
all three are caught at tier 1 with their killers verified (campaign `bf4128ecd290fbe4`). Nothing
from M2 is carried.
