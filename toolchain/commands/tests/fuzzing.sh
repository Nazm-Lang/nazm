#!/usr/bin/env bash
# `@fuzz` functions (`openspec/changes/testing`, A and B): an input of every type a value is made for, the smallest input that
# fails, inputs kept and run again; and the snapshots of tests (C). macOS and Linux.
#
#   fuzzing.sh NAZM OUT [PART]...     NAZM_PIPELINE, NAZM_NZCG and NAZM_LIBRARY as for any checkout build
#
# Nothing outside OUT is written.
set -u
[ $# -ge 2 ] || { echo "usage: fuzzing.sh NAZM OUT [smallest|types|saved|longer|refused|snapshots]..." >&2; exit 5; }
case $(uname -s) in Darwin | Linux) ;; *) echo "skipped: macOS and Linux only so far"; exit 0 ;; esac
unset NAZM_RESULT_REPORT
nazm=$1; mkdir -p "$2"; out=$(cd "$2" && pwd -P); shift 2
[ $# -gt 0 ] || set -- smallest types saved longer refused snapshots
ran=0; bad=0

# `want STATUS TEXT COMMAND...`: the command ends with STATUS and what it writes holds TEXT; `wont`, holds no TEXT.
said=""
want() { look yes "$@"; }
wont() { look no "$@"; }
look() {
    local holds=$1 status=$2 text=$3 got has=no
    shift 3
    said=$("$@" 2>&1); got=$?
    ran=$((ran + 1))
    [[ "$said" == *"$text"* ]] && has=yes
    if [ "$got" != "$status" ] || [ "$has" != "$holds" ]; then
        bad=$((bad + 1))
        echo "FAILED line ${BASH_LINENO[1]}: wanted $status and ($holds) \`$text\`, got $got: $*"
        printf '%s\n' "$said" | head -20 | sed 's/^/    /'
    fi
}
# `also TEXT`: what the command before wrote holds TEXT too.
also() { ran=$((ran + 1)); [[ "$said" == *"$1"* ]] || { bad=$((bad + 1)); echo "FAILED line ${BASH_LINENO[0]}: no \`$1\` in:"; printf '%s\n' "$said" | head -20 | sed 's/^/    /'; }; }
part() { rm -rf "$out/$1"; mkdir -p "$out/$1"; cd "$out/$1" || exit 1; }

# The smallest input, by the build and by the interpreter, for a failure said and for a trap.
smallest() {
    part smallest
    cat > s.nz <<'N'
enum Tree { Leaf, Node(l: Box[Tree], v: Int8, r: Box[Tree]) }

fn depth(t: Tree) -> Int {
    match t {
        Tree.Leaf() => 0,
        Tree.Node(l: l, v: _, r: r) => {
            let (a, b) = (depth(box_get(l)), depth(box_get(r)));
            1 + if a > b { a } else { b }
        },
    }
}

@fuzz fn big(xs: Vec[Int], deep: Bool) -> Result[Int, Str] {
    for x in xs { if x > 300 && deep { return Err(f"{x} is big") } }
    Ok(0)
}
@fuzz fn adds(a: Int, b: Int) -> Result[Int, Str] { Ok(a + b) }
@fuzz fn trees(t: Tree, s: Str) -> Result[Int, Str] { if depth(t) > 1 && str_len(s) > 2 { Err("deep") } else { Ok(0) } }
// Two ways to fail: a smaller input must fail as the first did, and not in the other way.
@fuzz fn two(a: UInt8, b: UInt8) -> Result[Int, Str] { if b > 3 { if a > 9 { Err("nine") } else { Ok(1 / (Int(b) - Int(b))) } } else { Ok(0) } }
@fuzz fn fine(a: Int) -> Result[Int, Str] { Ok(0) }
N
    want 1 'xs = [301]' "$nazm" test s.nz --filter s::big; also 'deep = true'; also 'again: nazm test s.nz --filter s::big --input '
    again=${said##*--input }; again=${again%%$'\n'*}
    want 1 '301 is big' "$nazm" test s.nz --filter s::big --input "$again"; also 'xs = [301]'
    want 1 'a = 1' "$nazm" test s.nz --filter s::adds; also 'b = 9223372036854775807'; also 'N0400'
    want 1 't = Tree.Node(l: Tree.Node(l: Tree.Leaf(), v: 0, r: Tree.Leaf()), v: 0, r: Tree.Leaf())' "$nazm" test s.nz --filter s::trees; also 's = "aaa"'
    want 1 'a = 10' "$nazm" test s.nz --filter s::two; also 'b = 4'; also 'it says: nine'
    want 1 'xs = [' "$nazm" test --interpret-only s.nz --filter s::big
    want 0 'ok    s::fine' "$nazm" test s.nz --filter s::fine
    want 1 '"input":{"bytes":"' "$nazm" test s.nz --filter s::big --json
    # The same again, to the byte.
    "$nazm" test s.nz --filter s::trees > one 2>&1; "$nazm" test s.nz --filter s::trees > two 2>&1
    ran=$((ran + 1)); cmp -s one two || { bad=$((bad + 1)); echo "FAILED: two runs differ"; }
}

# A value of every type, printed; no bytes are the smallest of each, and edges are met.
types() {
    part types
    cat > t.nz <<'N'
struct P { x: Int, tag: Option[Str] }
enum E { A, B(n: UInt16), C(p: P, q: Vec[P]) }
@fuzz fn all(a: (Int, UInt8), f: Float64, g: Float32, b: Bytes, r: Result[Str, Int32], i: Ints, s: Strs, e: E, o: Option[Box[P]], io: IoCap) -> Result[Int, Str] { Err("shown") }
@fuzz fn least(x: Int) -> Result[Int, Str] { if x == 0 - 9223372036854775807 - 1 { Err("least") } else { Ok(0) } }
@fuzz fn most(x: UInt64) -> Result[Int, Str] { if x == 18446744073709551615 { Err("most") } else { Ok(0) } }
@fuzz fn none(f: Float64) -> Result[Int, Str] { if f != f { Err("not a number") } else { Ok(0) } }
@fuzz fn text(s: Str) -> Result[Int, Str] { for i in 0..str_len(s) { if str_byte(s, i) == 34 { return Err("a quote") } } Ok(0) }
@fuzz fn variants(e: E) -> Result[Int, Str] { match e { E.C(p: p, q: q) => if vec_len(q) == 2 { Err("two") } else { Ok(0) }, E.A() => Ok(0), E.B(n: _) => Ok(0) } }
@fuzz fn raw(b: Bytes) -> Result[Int, Str] { if bytes_len(b) > 2 && Int(bytes_get(b, 2)) > 100 { Err("x") } else { Ok(0) } }
N
    want 1 'a = (0, 0)' "$nazm" test t.nz --filter t::all --input ''
    for v in 'f = 0' 'g = 0' 'b = []' 'r = Ok("")' 'i = []' 's = []' 'e = E.A()' 'o = None' 'shown'; do also "$v"; done
    want 1 'x = -9223372036854775808' "$nazm" test t.nz --fuzz 2000 --filter t::least
    want 1 'x = 18446744073709551615' "$nazm" test t.nz --fuzz 2000 --filter t::most
    want 1 'not a number' "$nazm" test t.nz --fuzz 2000 --filter t::none
    want 1 's = "\""' "$nazm" test t.nz --fuzz 1000 --filter t::text
    want 1 'e = E.C(p: P(x: 0, tag: None), q: [P(x: 0, tag: None), P(x: 0, tag: None)])' "$nazm" test t.nz --fuzz 1000 --filter t::variants
    want 1 'b = 000065 (bytes' "$nazm" test t.nz --filter t::raw
}

# Kept with `--save` alone; tried first; gone when the function is right again.
saved() {
    part saved
    printf '@fuzz fn f(x: Int) -> Result[Int, Str] { if x > 300 { Err("big") } else { Ok(0) } }\n' > v.nz
    want 1 'x = 301' "$nazm" test v.nz
    ran=$((ran + 1)); [ ! -e fuzz ] || { bad=$((bad + 1)); echo "FAILED: an input was kept without --save"; }
    want 1 'saved: fuzz/v/f/' "$nazm" test v.nz --save
    # With no generated input at all, the one kept still fails; and a build and the interpreter both try it.
    want 1 'fails again on fuzz/v/f/' "$nazm" test v.nz --fuzz 0; also 'x = 301'
    want 1 'fails again on fuzz/v/f/' "$nazm" test v.nz --fuzz 0 --interpret-only
    printf '@fuzz fn f(x: Int) -> Result[Int, Str] { Ok(0) }\n' > v.nz
    want 0 'ok    v::f' "$nazm" test v.nz
    printf 'not hexadecimal\n' > fuzz/v/f/other.hex
    want 0 'ok    v::f' "$nazm" test v.nz
}

# `--fuzz-time`: failures the ordinary inputs do not find, one that needs what an earlier input reached, a trap, and what it cannot do.
longer() {
    part longer
    cat > l.nz <<'N'
fn named(b: Bytes) -> Bool {
    for i in 0..4 { if i >= bytes_len(b) || Int(bytes_get(b, i)) != str_byte("NAZM", i) { return false } }
    true
}
@fuzz fn number(a: Int, b: UInt32) -> Result[Int, Str] { if a == 123456789012 { if b == 3735928559 { return Err("both") } } Ok(0) }
@fuzz fn steps(b: Bytes) -> Result[Int, Str] { if named(b) { Err("the name") } else { Ok(0) } }
@fuzz fn trap(a: Int) -> Result[Int, Str] { Ok(if a == 987654321 { 1 / (a - a) } else { 0 }) }
@fuzz fn fine(s: Str) -> Result[Int, Str] { Ok(str_len(s)) }
N
    want 0 '4 of 4 passed' "$nazm" test l.nz
    want 1 'b = 3735928559' "$nazm" test l.nz --fuzz-time 30 --filter l::number; also 'a = 123456789012'; also 'for up to 30 s'
    want 1 '= 4e415a4d (bytes' "$nazm" test l.nz --fuzz-time 30 --filter l::steps --save; also 'saved: fuzz/l/steps/'
    want 1 'fails again on fuzz/l/steps/' "$nazm" test l.nz --filter l::steps
    want 1 'N0401' "$nazm" test l.nz --fuzz-time 30 --filter l::trap; also 'a = 987654321'
    want 0 'ok    l::fine' "$nazm" test l.nz --fuzz-time 1 --filter l::fine; also 'for 1 s: '
    want 1 '"bytes":"4e415a4d"' "$nazm" test l.nz --fuzz-time 30 --filter l::steps --json
    want 5 'cannot be used with' "$nazm" test l.nz --fuzz-time 1 --interpret-only
    # What was asked for and not done is no pass.
    printf '#!/bin/sh\ncase "$*" in *guide:*) echo no >&2; exit 1 ;; esac\nexec "%s" "$@"\n' "$nazm" > driver; chmod +x driver
    want 1 'not fuzzed for longer: ' env NAZM_TEST_DRIVER="$out/longer/driver" "$nazm" test l.nz --fuzz-time 1 --filter l::fine
}

# What no value can be made for, and `--input` where it means nothing.
refused() {
    part refused
    bad_type() { printf '%s\n' "$1" > r.nz; want "${3:-1}" "$2" "$nazm" check r.nz; }
    bad_type '@fuzz fn f(x: fn() -> Int) -> Result[Int, Str] { Ok(0) }' 'makes no value of'
    bad_type 'struct G[T] { x: T } @fuzz fn f(x: G[Int]) -> Result[Int, Str] { Ok(0) }' 'makes no value of `G[Int]`'
    bad_type 'struct S { c: Chan[Int] } @fuzz fn f(x: Vec[S]) -> Result[Int, Str] { Ok(0) }' 'makes no value of `Chan[Int]`'
    bad_type '@fuzz fn f(io: IoCap) -> Result[Int, Str] { Ok(0) }' 'N0619'
    bad_type '@fuzz fn f(io: IoCap, x: Int) -> Result[Int, Str] { Ok(0) }' 'N0619'
    bad_type 'struct S { c: Vec[Int], n: Int } fn main() -> Int { 0 } @fuzz fn f(x: Vec[S]) -> Result[Int, Str] { Ok(0) }' 'ok' 0
    printf '@fuzz fn f(x: Int) -> Result[Int, Str] { Ok(0) }\n@fuzz fn g(x: Int) -> Result[Int, Str] { Ok(0) }\n@test fn h() -> Result[Int, Str] { Ok(0) }\n' > i.nz
    want 5 'hexadecimal' "$nazm" test i.nz --filter i::f --input xyz
    want 5 'for one `@fuzz` function' "$nazm" test i.nz --input 00
    want 5 'for one `@fuzz` function' "$nazm" test i.nz --filter i::h --input 00
    want 0 'x = 0' "$nazm" test i.nz --filter i::f --input 00
}

# A snapshot is held to the accepted one, written by `--accept` alone, and a file of its test's folder whatever it is named.
snapshots() {
    part snapshots
    shot() { printf 'use "@std/snapshot"\n@test fn menu(out: OutCap) -> Result[Int, Str] { snapshot(out, "%s", "%s"); %s Ok(0) }\nfn main() -> Int { 0 }\n' "$1" "$2" "${3:-}" > n.nz; }
    shot first 'one\ntwo\n'
    want 1 'no snapshot is accepted in snapshots/n/menu/first.txt' "$nazm" test n.nz
    ran=$((ran + 1)); [ ! -e snapshots ] || { bad=$((bad + 1)); echo "FAILED: a snapshot was written without --accept"; }
    want 0 'accepted: snapshots/n/menu/first.txt' "$nazm" test n.nz --accept
    printf 'one\ntwo\n' > wanted; ran=$((ran + 1)); cmp -s wanted snapshots/n/menu/first.txt || { bad=$((bad + 1)); echo "FAILED: not the text that was made"; }
    want 0 'ok    n::menu' "$nazm" test n.nz; wont 0 'accepted' "$nazm" test n.nz --accept
    shot first 'one\n2\n'
    want 1 'line 2' "$nazm" test n.nz; also 'accepted: two'; also 'now:      2'
    wont 1 'nazm-snapshot' "$nazm" test n.nz
    # A failure the snapshot has nothing to do with is still one, and accepting does not hide it.
    shot first 'one\n2\n' 'if true { return Err("no") };'
    want 1 'no' "$nazm" test n.nz --accept
    # Text that looks like a snapshot's first line is text.
    shot first 'nazm-snapshot: x 3\nabc'; want 0 'ok    n::menu' "$nazm" test n.nz --accept
    ran=$((ran + 1)); [ "$(ls snapshots/n/menu)" = first.txt ] || { bad=$((bad + 1)); echo "FAILED: more was written than was made"; }
    for n in ../../../up a/b .hidden ''; do shot "$n" x; want 1 "a snapshot's name is" "$nazm" test n.nz --accept; done
    ran=$((ran + 1)); [ ! -e ../up.txt ] && [ ! -e up.txt ] || { bad=$((bad + 1)); echo "FAILED: a snapshot was written outside"; }
    shot first x 'snapshot(out, "first", "y");'; want 1 'two snapshots' "$nazm" test n.nz --accept
    # The build and the interpreter must print the same.
    printf 'use "@std/snapshot"\n@test fn menu(out: OutCap, io: IoCap) -> Result[Int, Str] { snapshot(out, "pid", int_to_str(os_pid())); Ok(0) }\nfn main() -> Int { 0 }\n' > n.nz
    want 1 'not the snapshot accepted' "$nazm" test n.nz --accept
}

for p in "$@"; do "$p"; done
echo "fuzzing: $ran checks, $bad failed"
[ "$bad" = 0 ]
