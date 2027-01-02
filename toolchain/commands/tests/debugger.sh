#!/usr/bin/env bash
# A `--debug` program under a real debugger (`openspec/changes/finding-problems`, D): stopped in a function with a variable of every kind, each
# is asked for by the path a person would type, and must be what the program put there. lldb on macOS, gdb on Linux and Windows.
#
#   debugger.sh NAZM OUT [PART]...      NAZM_PIPELINE, NAZM_NZCG and NAZM_LIBRARY as for any checkout build
set -u
[ $# -ge 2 ] || { echo "usage: debugger.sh NAZM OUT [values|steps]..." >&2; exit 5; }
nazm=$1; mkdir -p "$2"; out=$(cd "$2" && pwd -P); shift 2
[ $# -gt 0 ] || set -- values steps
cd "$out" || exit 1
ran=0; bad=0
fail() { bad=$((bad + 1)); echo "FAILED: $*"; }
case $(uname -s) in Darwin) with=lldb ;; *) with=gdb ;; esac
if ! command -v $with > /dev/null; then
    if [ "${NAZM_REQUIRE_HOST_TOOLS:-}" = 1 ]; then echo "FAILED: there is no $with here"; exit 1; fi
    echo "skipped: there is no $with here"; exit 0
fi

cat > shown.nz <<'N'
struct Point { x: Int, y: Int }
struct Line { from: Point, to: Point, name: Str }
struct Node { value: Int, next: Option[Box[Node]] }
enum Shape { Dot, Circle(at: Point, r: Int), Named(who: Str) }
enum Side { Left, Right }
struct Mixed { flag: Bool, big: Int, tiny: UInt8, wide: Int, half: Int32 }
fn stop_here(n: Int) -> Int { n + 1 }
fn look(line: Line, shape: Shape, n: Int) -> Int {
    let small: UInt8 = 200;
    let below: Int32 = -70000;
    let half = 0.5;
    let yes = true;
    let word = "hello";
    let side = Side.Right;
    let dot = Shape.Dot;
    let named = Shape.Named(who: "bob");
    let pair = (7, "seven");
    let some: Option[Int] = Some(41);
    let none: Option[Int] = None;
    let held: Option[Box[Point]] = Some(box_new(Point(x: 8, y: 9)));
    let gone: Option[Box[Point]] = None;
    let xs = ints_new();
    ints_push(xs, 11);
    ints_push(xs, 22);
    let words = strs_new();
    strs_push(words, "first");
    let lines: Vec[Line] = vec_new();
    vec_push(lines, line);
    let chain = Node(value: 1, next: Some(box_new(Node(value: 2, next: None))));
    let boxed = box_new(Point(x: 3, y: 4));
    let mixed = Mixed(flag: true, big: 101, tiny: 7, wide: 102, half: -3);
    let c = chan_new(1);
    let got = stop_here(n);
    got + line.to.x + ints_get(xs, 0) + vec_len(lines) + chain.value + strs_len(words) + box_get(boxed).x
}
fn main() -> Int {
    let l = Line(from: Point(x: 1, y: 2), to: Point(x: 5, y: 6), name: "edge");
    look(l, Shape.Circle(at: Point(x: 30, y: 40), r: 50), 12) - 35
}
N

# The debugger's answers to the commands in the file $1, stopped in `stop_here` and gone one call up.
session() {
    if [ $with = lldb ]; then
        { echo 'breakpoint set --name stop_here'; echo run; cat "$1"; echo quit; } > said.lldb
        python3 -I -c 'import os, signal, sys; signal.alarm(120); os.execvp(sys.argv[1], sys.argv[1:])' lldb -b -s said.lldb ./shown < /dev/null 2>&1
    else
        { echo 'set confirm off'; echo 'set pagination off'; echo 'break stop_here'; echo run; cat "$1"; echo 'kill'; } > said.gdb
        timeout 120 gdb -nx -batch -x said.gdb ./shown < /dev/null 2>&1
    fi
}

values() {
    # PATH VALUE: a character's number and its quoted form are both taken.
    cat > wanted <<'W'
n 12
line.from.x 1
line.to.y 6
line.name.len 4
line.name.data[0] 'e'
shape.tag Circle
shape.Circle.at.y 40
shape.Circle.r 50
small 200
below -70000
half 0.5
yes true
word.len 5
word.data[4] 'o'
side Right
dot.tag Dot
named.tag Named
named.Named.who.len 3
named.Named.who.data[2] 'b'
some.tag Some
some.Some.value 41
none.tag None
held.Some.value->value.y 9
gone.Some.value null
xs->len 2
xs->data[1] 22
words->data[0].len 5
lines->len 1
lines->data[0].to.x 5
chain.value 1
chain.next.Some.value->value.value 2
chain.next.Some.value->value.next.Some.value null
boxed->value.x 3
mixed.flag true
mixed.big 101
mixed.wide 102
mixed.half -3
W
    echo up > ask
    local path value got
    while read -r path value; do
        if [ $with = lldb ]; then
            echo "script print('ASKED $path')"
            case $path in small) echo "frame variable -f u $path" ;; *) echo "frame variable $path" ;; esac
        else printf 'echo ASKED %s\\n\nprint %s\n' "$path" "$path"; fi
    done < wanted >> ask
    session ask > values.log
    while read -r path value; do
        ran=$((ran + 1))
        got=$(awk -v p="ASKED $path" '$0 == p { on = 1; next } /^ASKED / { on = 0 } on && / = / { print; exit }' values.log | sed 's/^.* = //')
        case $value in
            null) case $got in NULL | 0x0 | 0x0000000000000000 | *' 0x0') got=null ;; esac ;;
            "'"*) got=${got##* } ;;
            200) got=${got%% *} ;;
        esac
        [ "$got" = "$value" ] || fail "$path is \`$got\`, not \`$value\`"
    done < wanted
    # And its type is called what the source calls it.
    if [ $with = lldb ]; then printf 'up\nframe variable lines shape pair c\n' > ask; else printf 'up\nwhatis *lines\nwhatis shape\nwhatis pair\nwhatis *c\n' > ask; fi
    session ask > types.log
    for t in 'Vec[Line]' 'Shape' '(Int, Str)' 'Chan'; do
        ran=$((ran + 1)); grep -qF "$t" types.log || fail "no type is called $t"
    done
}

# From a stop to the next line, and back out to the caller, by the lines of the source.
steps() {
    printf 'finish\nnext\nbt\n' > ask
    session ask > steps.log
    for want in 'shown.nz:7' 'look' 'main' 'shown.nz:3[2345]'; do
        ran=$((ran + 1)); grep -q "$want" steps.log || fail "the session never names $want"
    done
}

ran=$((ran + 1))
"$nazm" build "$out/shown.nz" --debug --no-cache -o "$out/shown" > build.log 2>&1 || { tail -5 build.log; fail "not built"; }
./shown; [ $? -eq 0 ] || fail "the program itself is wrong: it ends with another status"
for p in "$@"; do "$p"; done
echo "debugger: $ran checks, $bad failed ($with)"
[ "$bad" = 0 ]
