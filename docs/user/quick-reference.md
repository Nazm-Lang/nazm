# Quick reference

One page for writing a small program: read input, work on text, lists and maps, print the result.
It is written for anyone, a person or a coding agent, who knows another language and wants the
Nazm spelling. Every example runs on toolchain 0.13.2. The [language guide](guide.md) explains the
language, and the [specification](spec.md) says what each construct means. `nazm docs --index` lists
both by section, offline.

## A whole program

```nazm
use "@std/io"

fn main(io: IoCap) {
    let mut total = 0
    for line in io_stdin_lines(io).unwrap_or([]) {
        for w in line.split(" ") {
            if w != "" {
                total += w.parse_int().unwrap_or(0)
            }
        }
    }
    println(total)
}
```

- `nazm check prog.nz` type-checks it; `printf '3 4\n10\n' | nazm run prog.nz` runs it and prints `17`.
- `main` takes `io: IoCap` when it reads input or files; printing needs nothing. It may return
  nothing, or `-> Int`, the exit status.
- A line break ends a statement; `;` is optional. A block's last expression, with no `;`, is its value.
- A function writes its parameter and result types: `fn add(a: Int, b: Int) -> Int { a + b }`. A
  function that reads input takes the `io` it needs from its caller, `fn words(io: IoCap) -> List[Str]`.

## Standard input

`use "@std/io"`, then read standard input **once**:

| What | How |
| --- | --- |
| Its lines | `io_stdin_lines(io).unwrap_or([])`: a `List[Str]` without the newlines; a last line without one still counts; empty input is no lines |
| All of it, as text | `bytes_to_str(io_stdin_read_all(io).unwrap_or(bytes_new(0)))` |
| A file | `read_file("in.txt")`, a `Str`; `file_exists(path)` first |

`read_file("/dev/stdin")` does not read a pipe: it stops the program with `N0407`. Use the `@std/io`
functions above.

## Output

`println(x)` prints a `Str`, a number, a `Bool` or a type with `Show`, and a newline; `print(s)` prints a `Str` without one. An `f"…"` string
interpolates: `println(f"{word} {count}")`, `f"{n + 1}"`.

## Values and control flow

```nazm
fn sign(n: Int) -> Str {
    if n < 0 { "negative" } else if n == 0 { "zero" } else { "positive" }
}

fn main() {
    let x = 5              // immutable
    let mut i = 0          // mutable
    i += 2                 // also -=, *=
    while i < 10 { i += 3 }
    for k in 0..3 { print(f"{k}") }   // 0, 1, 2
    println("")
    let parity = if x % 2 == 0 { "even" } else { "odd" }
    println(f"{sign(x)} {parity} {i}")
}
```

`break` and `continue` work in `while` and `for`. `Int` is 64-bit and checked: an overflow (`N0400`)
or a division by zero (`N0401`) stops the program, and `/` truncates toward zero (`-7 / 2` is `-3`).
`Bool` is `true` or `false`, with `&&`, `||` and `!`.

## Strings

A `Str` is bytes. There are no character literals: a byte is an `Int`, so compare `s.byte(i)` with
`40` or with `"(".byte(0)`.

| What | How |
| --- | --- |
| Length in bytes, one byte | `s.len()`, `s.byte(i)` |
| Part, join | `s.slice(start, end)`, `a + b` |
| Compare | `a == b`, `a < b` (byte order), `a.compare(b)` (`-1`, `0`, `1`) |
| Split | `s.split(" ")` (empty pieces kept: skip `""`), `s.lines()` |
| Trim, case | `s.trim()`, `s.to_lower()`, `s.to_upper()` (ASCII) |
| Search | `s.contains(t)`, `s.starts_with(t)`, `s.ends_with(t)`, `s.find(t)` (an `Option[Int]`) |
| Rewrite | `s.replace(from, to)`, `s.repeat(n)` |
| Text to `Int` | `s.parse_int()`, a `Result`: `s.parse_int().unwrap_or(0)` |
| `Int` to text | `f"{n}"` or `int_to_str(n)` |
| A byte to text | `str_from_byte(72)` is `"H"` |
| Classify a byte | `text_is_digit(b)`, `text_is_alpha(b)`, `text_is_space(b)` |

## Lists

A list is shared, not copied: two names for one list see the same items.

| What | How |
| --- | --- |
| Make | `let v = [3, 1, 2]`; an empty one writes its type, `let v: List[Str] = []` |
| Add, remove last | `v.push(x)`, `v.pop()` (answers the item) |
| Size, read, write | `v.len()`, `v[i]`, `v[i] = x` |
| Loop | `for x in v { … }`, or `for i in 0..v.len() { … v[i] … }` |
| Sorted copy | `v.sort()` for `Int` or `Str` items; any order: `vec_sort_by(v, \|a, b\| a.len() < b.len())` |

`List[Int]` is also written `Ints`, and `List[Str]` `Strs`; messages use those names.

## Maps

```nazm
fn main() {
    let counts: Map[Str, Int] = {}
    for w in "b a b".split(" ") {
        counts[w] += 1                 // an absent key starts at 0
    }
    counts["c"] = 7
    println(f"{counts.at_or("a", 0)} {counts.has("z")} {counts.len()}")
    for e in counts.sort_by(|a, b| a.0 < b.0) {
        println(f"{e.0} {e.1}")        // a 1, b 2, c 7
    }
}
```

- `m[k]` stops the program if `k` is absent (`N0405`); `m.at_or(k, fallback)` does not, and `m.get(k)` is an `Option`.
- In `m[k] += 1` the key is a name, a number or a string: bind a computed key first,
  `let k = w.to_lower()`.
- A `for` loop does not take a map: write `for k in m.keys()`. The keys come in the table's order:
  sort them, `m.keys().sort()`, or use `m.sort_by(less)`, a list of `(key, value)` pairs, `e.0` and `e.1`.
  `m.top(n)` is the `n` largest values, largest first.

## Option and Result

```nazm
fn half(n: Int) -> Result[Int, Str] {
    if n % 2 == 0 { Ok(n / 2) } else { Err("odd") }
}

fn quarter(n: Int) -> Result[Int, Str] {
    let h = half(n)?                   // an Err returns at once
    half(h)
}

fn main() {
    match quarter(12) {
        Ok(v) => println(f"ok {v}")
        Err(e) => println(f"error: {e}")
    }
    println(quarter(6).unwrap_or(-1))  // -1
    if let Some(i) = "hello".find("l") { println(i) }   // 2
}
```

## Records and enums

```nazm
struct Point {
    x: Int,
    y: Int,
}

enum Shape {
    Circle(r: Int),
    Dot,
}

fn area(s: Shape) -> Int {
    match s {
        Circle(r) => 3 * r * r
        Dot => 0
    }
}

fn main() {
    let p = Point(x: 1, y: 2)          // or Point(1, 2)
    println(f"{p.x + p.y} {area(Circle(2))} {area(Dot)}")
}
```

A tuple is `(1, "x")`, read as `t.0` and `t.1` or taken apart, `let (a, b) = t`.

## Names from other languages

| Elsewhere | Nazm |
| --- | --- |
| `len(s)`, `s.length` | `s.len()` |
| `str(n)`, `n.toString()` | `f"{n}"`, `int_to_str(n)` |
| `int(s)`, `parseInt(s)` | `s.parse_int()`, a `Result` |
| `input()`, `readline()`, `sys.stdin.read()` | `io_stdin_lines(io)`, `io_stdin_read_all(io)` with `use "@std/io"` |
| `sorted(xs)`, `xs.sort()` | `xs.sort()`, a sorted copy |
| `dict`, `{}` | `let m: Map[Str, Int] = {}` |
| `'c'` | `"c".byte(0)` |
| `String`, `Vec<T>` | `Str`, `List[T]` |

## When the checker refuses

| Message | Fix |
| --- | --- |
| `N0201`: `X` is not a function | The name is not Nazm's (see the table above), or its module is not imported: `io_stdin_lines` needs `use "@std/io"` |
| `N0605`: no trait gives `T` a method `m` | `x.m()` is the function `<type>_m(x)`, and there is none: check the name in the tables above. Fix this first; errors after it often follow from it |
| `N0100`: a compound assignment's index is a name… | Bind the key: `let k = …`, then `m[k] += 1` |
| `N0001`: `'` is not valid here | No character literals: `"c".byte(0)` |
| `N0618` on `[]` | An empty list writes its type: `let v: List[Int] = []` |
| `N0407` at run time | A file could not be read; standard input is read with `@std/io` |

The [diagnostics page](diagnostics.md) explains every code.
