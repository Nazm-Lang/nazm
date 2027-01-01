# Design

Only D1 is built. D2 to D5 are proposals: their syntax may change when they are built, and each change is recorded here.

## D1. Loop labels (built)
`rows: for …`, `break rows`, `continue rows` (`docs/user/spec.md`, *Loop labels*). No `'`, which the lexer has no other use
for. Core IR's `break` and `continue` already name their loop by number, so nothing after the front end changes. The
checker resolves a label to a number of loops outwards, and the lowering reads that, so the two cannot disagree.

## D2. Moving into a task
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
