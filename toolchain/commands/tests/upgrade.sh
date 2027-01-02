#!/usr/bin/env bash
# `nazm fix --from VERSION`: programs as an earlier Nazm took them, brought to this one, which then runs them as that one did.
#
#   upgrade.sh NAZM OUT [REPO]     REPO: a clone with the release tags, whose own old programs are brought here too
set -u
unset NAZM_RESULT_REPORT
nazm=$1; mkdir -p "$2"; out=$(cd "$2" && pwd); repo=${3:-}
ran=0; bad=0
fail() { bad=$((bad + 1)); echo "FAILED: $*"; }
# upgraded NAME FROM WANT: NAME.nz brought here prints WANT and is found right; a second time changes nothing more.
upgraded() {
  ran=$((ran + 1))
  "$nazm" fix --from "$2" --apply "$1.nz" > "$1.said" 2>&1 || { fail "$1: $(grep -v '^  ' "$1.said" | tail -3 | tr '\n' '|')"; return; }
  local got; got=$("$nazm" run --interpret "$1.nz" 2> "$1.err"); local rc=$?
  [ "$rc" = 0 ] && [ "$got" = "$3" ] || { fail "$1 says $got and ends $rc: $(head -c 300 "$1.err")"; return; }
  cp "$1.nz" "$1.once"; "$nazm" fix --from "$2" --apply "$1.nz" > /dev/null 2>&1; cmp -s "$1.nz" "$1.once" || fail "$1 is changed a second time"
}
has() { ran=$((ran + 1)); grep -qF -- "$2" "$1" || fail "$1 has no \`$2\`"; }
cd "$out" || exit 2

cat > sequence.nz <<'N'
struct Tree { n: Int, kids: List[Tree] }
fn total(t: Tree) -> Int { let mut s = t.n; for k in t.kids { s = s + total(k); } s }
fn main(out: OutCap) -> Int ! { io } {
    let leaf = Tree(n: 2, kids: list_empty[Tree]());
    let kids = vec_new[Tree](); vec_push(kids, leaf); vec_push(kids, leaf);
    let t = Tree(n: 1, kids: list_from_vec(kids));
    let words: Str = "List[Int]"; // List[Int] in a comment
    println(total(t)); println(f"{list_len(t.kids)} {words}"); 0
}
N
upgraded sequence 0.10 "5
2 List[Int]"
has sequence.nz 'kids: Chain[Tree]'; has sequence.nz '// List[Int] in a comment'

cat > array.nz <<'N'
struct P { a: Int }
fn sum(xs: [Int; 3]) -> Int { xs[0] + xs[1] + xs[2] }
fn main() -> Int {
    let a = [1, 2, sum([1, 1, 1])];
    let mut b = a; b[0] = 9;
    let g = [[1, 2], [3, 4]]
    let p = [P(a: 7)];
    let z = [0; 3];
    println(sum(a)); println(sum(b)); println(g[1][0] + p[0].a + sum(z)); 0
}
N
upgraded array 0.10 "6
14
10"
has array.nz 'let a: [Int; 3] = ['; has array.nz 'let g: [[Int; 2]; 2] = ['; has array.nz 'let p: [P; 1] = ['; has array.nz 'let z = [0; 3]'

cat > scope.nz <<'N'
fn main() -> Int {
    let a = 1;
    let c = 10;
    let (a, b) = (a + 1, 5);
    let (c, d) = (c + a, a);
    let f = |a: Int| a + b;
    println(f(a) + a); println(f"{a} {c} {d}"); 0
}
N
upgraded scope 0.10 "9
2 12 2"

# The second is another kind of value, its statement ends with its line, and a block inside has one more.
cat > kinds.nz <<'N'
fn main() -> Int {
    let a = 1
    let (b, n) = (a, 2)
    let (a, m) = ("text", a + n)
    println(a)
    if m == 3 { let a = 5; println(a + b) }
    println(a.len())
    0
}
N
upgraded kinds 0.10 "text
6
4"

cat > names.nz <<'N'
use "named.nz"
struct TaskStart { n: Int }
impl TaskStart { fn get(self: TaskStart) -> Int { self.n } }
fn main() -> Int { let h = handle(3); let s = TaskStart(n: h.n); println(s.get()); 0 }
N
printf 'pub struct TaskHandle { n: Int }\npub fn handle(n: Int) -> TaskHandle { TaskHandle(n: n) }\n' > named.nz
upgraded names 0.11.0 3
has named.nz 'pub struct OwnTaskHandle {'

printf 'fn twice(n: Int) -> Int { n * 2 }\nfn main() -> Int ! {io} {\n    println(twice\n        (4) + [5, 6]\n        [1]);\n    0\n}\n' > lines.nz
upgraded lines 0.9 14

# A use of the second name that the checker did not read, in an arm whose pattern is wrong: left whole for a person, not renamed by half.
printf 'fn main() -> Int {\n    let a = 1;\n    let (a, b) = (2, 3);\n    let c = a;\n    match Some(b) { Sme(x) => a, _ => c }\n}\n' > half.nz; cp half.nz half.was
ran=$((ran + 1)); "$nazm" fix --from 0.10 --apply half.nz > half.said 2>&1; cmp -s half.nz half.was || fail "half of a name's uses are renamed"
has half.said 'and every `a` after it in the block'
# What is meant is not known: shown, and left.
printf 'fn twice(n: Int) -> Int ! {} { n * 2 }\nfn main() -> Int {\n    twice(2);\n    0\n}\n' > thrown.nz; cp thrown.nz thrown.was
ran=$((ran + 1)); "$nazm" fix --from 0.11 --apply thrown.nz > thrown.said 2>&1; cmp -s thrown.nz thrown.was || fail "a call is silenced unasked"
has thrown.said 'not applied — it needs review'
# A program of today is not touched without `--from`, and nothing is written without `--apply`.
printf 'fn main() -> Int { let a = [1, 2]; a.push(3); a.len() - 3 }\n' > now.nz; cp now.nz now.was
ran=$((ran + 1)); "$nazm" fix --apply now.nz > /dev/null 2>&1; cmp -s now.nz now.was || fail "a program of today is changed"
ran=$((ran + 1)); "$nazm" fix --from 0.10 now.nz > now.said 2>&1; cmp -s now.nz now.was || fail "written without --apply"
has now.said 'would apply'
# A name the program has for itself keeps its meaning.
printf 'struct List[T] { one: T }\nfn list_len(x: List[Int]) -> Int { x.one }\nfn main() -> Int { list_len(List(one: 0)) }\n' > mine.nz; cp mine.nz mine.was
ran=$((ran + 1)); "$nazm" fix --from 0.10 --apply mine.nz > /dev/null 2>&1; cmp -s mine.nz mine.was || fail "the program's own List is renamed"
for v in 11 1.0 0.x 0.10.0.1 ''; do ran=$((ran + 1)); "$nazm" fix --from "$v" now.nz > /dev/null 2>&1 && fail "--from '$v' is taken"; done

# The programs each release promised to go on running (tests/compat), as its tag has them, with what they printed then.
if [ -n "$repo" ]; then
  for from in 0.9.0 0.10.0 0.11.0 0.12.0; do
    mkdir -p "old-$from" && git -C "$repo" archive "v$from" tests/compat/v1/run | tar -x -C "old-$from" || { fail "no v$from"; continue; }
    for p in "old-$from"/tests/compat/v1/run/*.nz; do
      [ -f "${p%.nz}.stdout" ] || continue
      ran=$((ran + 1))
      "$nazm" fix --from "$from" --apply "$p" > "${p%.nz}.said" 2>&1 || { fail "$p: $(grep -v '^  ' "${p%.nz}.said" | tail -2 | tr '\n' '|')"; continue; }
      (cd "$(dirname "$p")" && NAZM_RESULT_REPORT=1 "$nazm" run --interpret "$(basename "$p")") > "${p%.nz}.got" 2> "${p%.nz}.err"
      cmp -s "${p%.nz}.got" "${p%.nz}.stdout" || fail "$p prints otherwise: $(diff "${p%.nz}.got" "${p%.nz}.stdout" | head -3 | tr '\n' '|') $(head -c 200 "${p%.nz}.err")"
    done
  done
fi
echo "upgrade: $ran checks, $bad failed"; [ "$bad" = 0 ]
