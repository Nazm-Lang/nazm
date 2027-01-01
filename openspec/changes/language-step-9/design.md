# Design

D1 and D2 are built. D3 to D5 are proposals: their syntax may change when they are built, and each change is recorded here.

## D1. Loop labels (built)
`rows: for …`, `break rows`, `continue rows` (`docs/user/spec.md`, *Loop labels*). No `'`, which the lexer has no other use
for. Core IR's `break` and `continue` already name their loop by number, so nothing after the front end changes. The
checker resolves a label to a number of loops outwards, and the lowering reads that, so the two cannot disagree.

## D2. Moving into a task (built)
`spawn work(give xs)` and `chan_give(c, xs)`: a list, map or other handle goes to another task without being copied, and
the giver has it no more.

- **Why it is refused now** (`N0321`): handle counts are not atomic, because no handle is ever in two tasks. That has to
  stay true, so what is given must be the only reference to its storage.
- **Checked when compiling:** `give` takes a local's name; using that local after it, in any path or a later round of a
  loop, is an error. So is giving a parameter's, a field's or a captured binding.
- **Checked when running:** other names may share the storage (`let b = a`), which the types do not say. The count must be
  1, and so must the count of every handle inside. A shared one ends the task with a failure of its own code, at the
  `give`. One comparison for a list of numbers or strings; a walk for a list of lists.
- **Alternative: a unique type** (Pony's `iso`, Rust's ownership) finds every mistake when compiling, but needs a second
  kind of type in each signature on the way. Rejected for 1.0; `give` does not prevent adding it later.
- **Open:** a function value or a cell inside what is given. Refused at first.

### As built
- **Codes:** `N0640` what may not be given, `N0641` used after it, `N0421` shared when running; `N0321` and `N0390` for the
  type. `compiler/sema.nz` (`give_safety`, `check_gives`).
- **Found unsound: "the count must be 1" alone.** The compiled program's counts are not the language's: `moves.nz` turns
  a last copy into a move and `borrows.nz` reads without counting, so an alias that is never used again, or one read by
  borrow, had no count. The first made the engines differ; the second would have given away what is still read. So in a
  program with a `give`, both passes leave alone every local that may hold a type given anywhere (`moves.nz`, `given`).
  Programs without one are compiled as before, byte for byte.
- **Found unsound: a copy and a release around the hand-over.** A `spawn` retains for its block and releases the
  argument after it starts the task; for a count that is not atomic that is a race. What is given is never counted up or
  down by the giver: `give` moves the bytes out of the local into a temporary, and the `spawn` or `chan_give` moves them on,
  each leaving its source empty, so every later release (the scope's end, a failure's, a kill's) finds nothing. A `spawn` empties
  the temporary before the task is started; a `chan_give` after the channel took the value, and if it did not (closed, or the
  wait cancelled) the temporary has it still and releases it.
- **Memory ordering.** What the giver wrote must be seen by the taker, and the taker's release must be seen by whoever
  uses the memory next. Nothing was added for either. A channel's slot is published by a release store of its sequence number
  and read by an acquire load, or changes hands under the channel's mutex; a task's block goes to another thread through a
  worker's queue (release and acquire), a mutex, or `pthread_create`; the last owner of a channel takes an acquire fence before it
  releases what is queued; a block of freed memory stays with the thread that freed it. These held for strings already, whose
  bytes are plain memory too. Checked by clang's thread sanitizer (`tests/language/README.md`): nothing on the program as
  built, races on the same program with the runtime's release and acquire made relaxed.
- **Refused beyond the proposal:** what a pattern, a `for` or `let (a, b) =` bound (the value it was read from holds it
  too, so it would always fail when running), a local a pending `defer` names, and one the `for` or `match` around the `give`
  reads. **Allowed beyond it:** `xs = …` after a `give` gives the local a new value.
- **A channel of sequences takes `chan_give` only.** `chan_send_of` and `sel_send` copy, so on one they are `N0390`. No
  generic function can get round that: `Chan[T]` of a type parameter was refused already.
- **Bytes** have an atomic count, which changes nothing here, and may be a view of a part of a buffer: a view holds the
  whole, so giving either while the other lives fails. `Bytes` over memory no Nazm buffer owns is refused when running.
- **The validator** holds the pipeline to it (`verify.nz`, `handed_over`): an operand of a `spawn` or a `chan_give` whose type can
  hold storage is a temporary only `give` assigns, and nothing copies such a value into a channel. Mutant kind 24.
- **No new runtime function**, so the runtime ABI stays 72.
- **A parameter cannot be given on.** The caller's reference stands until the call returns, so the count could not be 1. A
  worker that returns what it was given receives it from a channel. Parameters that take ownership are a later step.

## D3. Generic traits
`trait Into[T] { fn into(self: Self) -> T; }`, `impl Into[Str] for Point`, `[P: Into[Str]]`. An impl is looked up by
trait, arguments and type; today `impl_of` has the trait and type alone. A type may implement `Into[Str]` and `Into[Int]`;
a call that fits both is `N0606`, and `Into[Str].into(p)` chooses.

## D4. Associated types
`trait Source { type Item; fn next(self: Self) -> Option[Self.Item]; }`, with `type Item = Int;` in the impl, and `S.Item`
in a function with `[S: Source]`. One per impl, so it follows from the type and is never inferred. Known once the function
is instantiated, as `S` itself is; before that it is a type of its own, equal only to itself. `for x in e` over any
type with `Source` is the use that justifies it, and comes with it.

## D5. Trait objects
`dyn Show` is a type; `dyn Show(p)` makes one from a value whose type has the impl. Explicit, since Nazm converts nothing
silently. `xs: Vec[dyn Show]` holds points beside circles.

- **Meaning:** the value, with the impl's function for each method of the trait: a record of closures over one value.
  Written so in Core IR it needs nothing new from the three engines. One allocation a method is the cost to measure; one
  shared table is the later improvement if it matters.
- **Which traits:** those whose methods mention `Self` only as `self`, and have no associated type.
- **What is known of a call:** the trait's declared effects, and unknown origin: what a call through a bound has now.
- **Crossing into a task, equality:** neither, as a function value.

## Order
D1, D2, D5, D3, D4. D2 and D5 give programs something they cannot do; D3 and D4 shorten what they can.
