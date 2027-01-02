# Design

All five are built. Where what was built differs from what was proposed, *As built* says so.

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
- **"The count must be 1" was not one rule.** The compiled program's counts are not the language's: `moves.nz` turns a
  last copy into a move and `borrows.nz` reads without counting, so an alias that is not used again had a count in the
  interpreter and none when compiled, and the same program failed in one and ran in the other. So in a program with a `give`,
  both passes leave alone every local that may hold a type given anywhere (`moves.nz`, `given`).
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

## D3. Generic traits (built)
`trait Into[T] { fn into(self: Self) -> T; }`, `impl Into[Str] for Point`, `[P: Into[Str]]`. An impl is looked up by
trait, arguments and type; today `impl_of` has the trait and type alone. A type may implement `Into[Str]` and `Into[Int]`;
a call that fits both is `N0606`, and `Into[Str].into(p)` chooses.

### As built
- **A trait as it is applied is a number** (`compiler/sema.nz`, `trait_ref`): a trait that is not generic is its own, and each
  list of arguments of a generic one is the next number after them. Every rule that compared traits compares these, so a
  program with no generic trait takes the same path and has the same Core IR, interface and digests, byte for byte.
- **Coherence is unification** (`impl_meeting`): two impls for one type are refused where their arguments can be made equal by
  some choice of the type's parameters, a parameter never being a type that holds itself. `N0600`.
- **Lookup:** the impls of the receiver's type, each at the receiver's arguments (`applied_for`). `N0606` lists those found, and
  the written arguments choose; what the result is used for does not. The impls never settle a type parameter: `N0354` asks for
  it. One impl today would settle it, and adding a second would then break callers in other modules.
- **Codes:** `N0350` to `N0354` for the arguments, as for types; `N0101` for what a trait's parameter would require; `N0337` for a
  private type in a public impl's or bound's arguments; no new code.
- **Core IR:** `call_trait` and an impl's row have `trait_args` where the trait is generic, and only then. A default body has the
  trait's parameters after `Self`. The schema stays `nazm.core-ir/3`.
- **Names:** an impl's functions are `Into<Str>/Point/into`. Square brackets would read as an instance's. An impl that would take
  another's name, for a type of the same name from another module, is numbered, `Name/Same~2/name`: until now such a pair was
  refused with errors about methods defined twice.
- **Builds** choose the impl by trait, arguments and type (`toolchain/pipeline/traits.nz`). **The interpreter** chose it by the
  value it was called on, which does not say which `Into[…]` is meant. `toolchain/interp/settle.nz` copies the generic functions
  that make such calls, and those that reach them, for each list of types they are used at, before the program starts. A program
  with no generic trait is not touched.
- **`dyn Into[Str]`** came with it: a record `dyn Into` with parameters, applied.
- **Interfaces:** a trait's `generics`, and `args` in impls, bounds and trait objects, written where there are some.
- **Provenance** needed nothing: a call through a bound counts every impl of the method, whatever the trait's arguments.
- **Refused now, accepted before by mistake:** `impl Show[Int] for P` where `Show` is not generic; an unknown requirement in an
  impl with no methods; `Show.show(x)` for an `x: T` with no bound, which failed when it ran.

## D4. Associated types (built)
`trait Source { type Item; fn next(self: Self) -> Option[Self.Item]; }`, with `type Item = Int;` in the impl, and `S.Item`
in a function with `[S: Source]`. One per impl, so it follows from the type and is never inferred. Known once the function
is instantiated, as `S` itself is; before that it is a type of its own, equal only to itself. `for x in e` over any
type with `Source` is the use that justifies it, and comes with it.

### As built
- **`S.Item` is a type parameter nobody writes.** After a function's own parameters stands one for each associated type of each
  trait they require (`compiler/sema.nz`, `item_params`), and a call settles it from the impl for `S` as soon as `S` is known
  (`settle_items`). So everything that handles a type parameter handles it: Core IR, both backends, the interpreter, and each rule
  that refuses an unknown type. Counts of written arguments, and the interface's `generics`, leave them out.
- **An argument never settles one.** `early(x: S.Item, s: S)` checks `x` again once `s` has said what `S` is.
- **Order.** What a parameter requires may name the associated types of parameters before it, `[S: Source, C: Conv[S.Item]]`. So one
  round in order settles them all, and `[S: Conv[S.Out]]`, which nothing could settle, is `N0305`.
- **An impl's own parameters** have them too: `impl[S: Source] Source for Every[S] { type Item = S.Item; }`. Its row in Core IR has
  `types`, what it gives, and `param_types`, which argument's impl each of its further parameters comes from; a build follows those
  (`toolchain/pipeline/traits.nz`, `own_args`). Both are written only where there are some. Coherence takes one for any type.
- **Codes:** `N0305` for a name that is none, `N0602`, `N0603` and `N0203` for what an impl gives, `N0337`, `N0642`; no new code.
- **`for`:** the trait is `Source` of `@std/iter`, which the checker knows by its module, as it knows `@std/hash`'s `Hash`. The call of
  `next` is recorded at the loop's name, and lowered as the `match` in a `while true` the specification shows: no new form in Core IR.
- **Where the trait is:** `library/preview/iter.nz`. The frozen seed's tests parse every file of `library/std` and hold its list to the
  1.0 manifest; `load.nz` (`std_folder`) finds the module as any standard one.
- **What one must have (2027-01-02):** `[S: Source, S.Item: Show]`. The parser hangs it on `S` (`items`, `ItemRequirement`), so a
  written parameter stays a name the program chose, and the checker files it as the bound of the parameter `S.Item` already is:
  method calls, `==`, the check at a call, provenance and both backends needed nothing (`compiler/sema.nz`, `item_bounds`). An
  impl's are kept beside its parameters' (`imhr`). In an interface their indices follow the parameters', as their types do.
  Not `where`: a word and a place for one need, where the list already says what each name must have. Not in the trait,
  `type Item: Show;`: it would bind every impl for the sake of some callers.
- **Adapters:** `source_collect`, `source_take` and `source_zip` in `@std/iter`.
- **Not built:** defaults, `S.Item` in a record's field (and so `map` and `filter`), a trait with associated types as what one must
  have, whose own would be `S.Item.Item`. None is prevented.

## D5. Trait objects (built)
`dyn Show` is a type; `dyn Show(p)` makes one from a value whose type has the impl. Explicit, since Nazm converts nothing
silently. `xs: Vec[dyn Show]` holds points beside circles.

- **Meaning:** the value, with the impl's function for each method of the trait: a record of closures over one value.
  Written so in Core IR it needs nothing new from the three engines. One allocation a method is the cost to measure; one
  shared table is the later improvement if it matters.
- **Which traits:** those whose methods mention `Self` only as `self`, and have no associated type.
- **What is known of a call:** the trait's declared effects, and unknown origin: what a call through a bound has now.
- **Crossing into a task, equality:** neither, as a function value.

### As built
- **Codes:** `N0642` a trait that cannot be one, `N0643` a value one cannot be made of; `N0616` for a value that could hold
  the object; `N0300`, `N0304`, `N0321`, `N0364`, `N0390`, `N0605` as for any type. `compiler/sema.nz` (`dyn_written`,
  `check_dyn`).
- **Core IR as proposed:** `dyn Show` is the record `MODULE::record dyn Show`, its fields function values, one a method.
  Making one is a block that holds the value and a record of closures over it; a call is `call_indirect` of a field. The
  closures' functions, `Show/dyn/Point/show#0`, are written by `core.nz` (`co_dyn_function`), once for a trait and type in
  each module that makes one: the checker has no function for them. `#` is how the interpreter knows a closure's
  function by its name. The schema is unchanged, `nazm.core-ir/3`.
- **One change in the engines:** a closure's function made in a generic function is now linked across units
  (`lir.nz`, `generic_uses`). Until now such a function was part of the instance; a trait object's belongs to none, and
  the program did not link.
- **Refused beyond the proposal, for soundness:** a value that can hold a function value or a trait object behind a handle
  that changes. `Group { items: Vec[dyn Show] }` made a `dyn Show` and pushed into its own `items` would own itself, and
  counts never free that. It is `N0616`, a closure's rule, and a trait object is a function value to it everywhere. A value
  whose type has a type parameter in it is refused too, since the parameter may become such a type.
- **The trait must be in scope to call a method**, as for a call on any value: else a module's check would depend on a
  trait it does not import, and a cached check would miss its changes.
- **`dyn Show` does not implement `Show`** and may not be given an impl. Forwarding could be added later.
- **Provenance:** better than unknown. A call may run any impl of the method in the program, or the trait's default, and
  carries what the value did. A call through a *bound* left the default out until then, so a default that reads
  a file could name a path to write; it is counted now.
- **Interfaces:** a type has the new form `{"dyn": TRAIT}`. The schema's number stays `nazm.interface/13`: no interface
  written before changes.
- **What it costs, counted** (`NAZM_MEMORY_REPORT`, a record of an `Ints` and an `Int`): 1 000 objects of a trait with one
  method allocate 1 000 closures, of one with three, 3 000, and nothing else; 1 000 calls on one object allocate nothing.
  Each closure copies the value, so a value with H handles is counted up M × H times for M methods. A call is two calls:
  the closure's function, through its pointer, then the method. One table a type and one shared box would make it one
  allocation and one call, and would change no program and no interface.
- **For D3 and D4:** a `dyn` type is its trait and a list of arguments, empty now, so `dyn Into[Str]` has a place. A trait
  with an associated type is to be refused by `N0642`, until `dyn Source[Item = Int]` is wanted.

## Order
D1, D2, D5, D3, D4. D2 and D5 give programs something they cannot do; D3 and D4 shorten what they can.
