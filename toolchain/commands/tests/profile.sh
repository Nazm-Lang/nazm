#!/usr/bin/env bash
# `nazm profile` (`openspec/changes/finding-problems`, A): the counts of a run, and where its time went, against programs whose
# time is known by how they are made. macOS, Linux and Windows.
#
#   profile.sh NAZM OUT [PART]...      NAZM_PIPELINE, NAZM_NZCG and NAZM_LIBRARY as for any checkout build
#
# Shares of time are held to wide bounds: a sample is a matter of chance, and the machine may be busy.
set -u
[ $# -ge 2 ] || { echo "usage: profile.sh NAZM OUT [counts|shares|recursion|ends|heap|busy|refused]..." >&2; exit 5; }
unset NAZM_RESULT_REPORT
nazm=$1; mkdir -p "$2"; out=$(cd "$2" && pwd -P); shift 2
[ $# -gt 0 ] || set -- counts shares recursion ends heap busy refused
cd "$out" || exit 1
ran=0; bad=0
# Windows names a program `NAME.exe`.
x=; [ "${OS:-}" = Windows_NT ] && x=.exe
fail() { bad=$((bad + 1)); echo "FAILED: $*"; }
# `holds FILE EXPRESSION WHAT`: of the document `d` and its samples `s`, in Python; `f` is a function's [self, total] of all.
holds() {
    ran=$((ran + 1))
    [ -s "$1" ] || { fail "$3: nothing was printed"; return; }
    python3 -I - "$1" "$2" <<'P' || fail "$3: $(head -c 2000 "$1")"
import json, sys
d = json.loads(open(sys.argv[1]).read())
s = d["samples"] or {"kept": 0, "functions": [], "stacks": []}
def f(name):
    for x in s["functions"]:
        if x["function"] == name: return [x["self"] / s["kept"], x["total"] / s["kept"]]
    return [0, 0]
h = d.get("heap") or {"held": [], "allocated": [], "stacks": []}
def mb(of, name, k="total"): return next((x[k] / 1e6 for x in h[of] if x["function"] == name), 0)
sys.exit(0 if eval(sys.argv[2]) else 1)
P
}

counts() {
    cat > counts.nz <<'N'
fn send(c: Chan, n: Int) -> Int { for i in 0..n { chan_send(c, i); } 0 }
fn main(out: OutCap, sp: SpawnCap) -> Int {
    let c = chan_new(2);
    scope { spawn send(c, 3); spawn send(c, 3); }
    let v = vec_new[Str]();
    print("ok\n");
    eprint("told\n");
    vec_len(v) + 3
}
N
    sed -i.bak 's/send(c, 3); spawn send(c, 3)/send(c, 1); spawn send(c, 1)/' counts.nz
    for backend in llvm nazm; do
        "$nazm" profile counts.nz --backend $backend > counts.json 2> counts.err || fail "counts under $backend: $(head -3 counts.err)"
        holds counts.json 'd["schema"] == "nazm.profile/3" and d["backend"] == "'$backend'" and d["exit"] == 3 and d["stdout_bytes"] == 3 and d["samples"] is None' "the run under $backend"
        holds counts.json 'd["scheduler"]["spawned"] == 2 and d["scheduler"]["joined"] == 2 and d["memory"]["channels"] == {"allocated": 1, "reclaimed": 1, "live": 0}' "the counts under $backend"
        ran=$((ran + 1)); [ "$(cat counts.err)" = told ] || fail "the program's errors are not shown alone: $(cat counts.err)"
    done
    # What a program is given after `--`.
    echo 'fn main(io: IoCap) -> Int { print(arg(1)); str_len(arg(0)) }' > args.nz
    "$nazm" profile args.nz -- one twelve > args.json 2> args.err
    holds args.json 'd["exit"] == 3 and d["stdout_bytes"] == 6' "the program's own arguments"
}

# One part of four in `one`, three in `three`, in `main` and in two tasks.
shares() {
    cat > shares.nz <<'N'
fn spin(n: Int) -> Int {
    let mut x = 1;
    for i in 0..n { x = (x * 31 + i) % 1000003; }
    x
}
fn three(n: Int) -> Int { spin(3 * n) + 1 }
fn one(n: Int) -> Int { spin(n) + 2 }
fn work(n: Int) -> Int {
    let mut r = 0;
    for _ in 0..150 { r = r + three(n) + one(n); }
    r
}
fn main(out: OutCap, sp: SpawnCap) -> Int {
    scope { spawn work(600000); spawn work(600000); }
    print(int_to_str(work(600000)));
    0
}
N
    "$nazm" profile shares.nz --opt-level 0 --flame shares.svg --folded shares.txt > shares.json 2> shares.err || fail "shares: $(head -3 shares.err)"
    holds shares.json 's["kept"] >= 100 and s["lost"] == 0' "enough samples"
    holds shares.json '0.65 < f("shares.nz::three")[1] < 0.85 and 0.15 < f("shares.nz::one")[1] < 0.35' "one part to three"
    holds shares.json 'f("shares.nz::spin")[0] > 0.9 and f("shares.nz::work")[0] < 0.05 and f("shares.nz::work")[1] > 0.9' "time in a function itself, and with what it calls"
    # Two thirds and one, on a machine with room: a thread that waits for a processor on a full one counts as one that runs.
    holds shares.json '0.3 < f("[task]")[1] < 0.95 and 0.05 < f("shares.nz::main")[1] < 0.7 and f("[task]")[1] + f("shares.nz::main")[1] > 0.9' "the tasks' time and main's"
    holds shares.json 'any(x["frames"][-4:] == ["shares.nz::main", "shares.nz::work", "shares.nz::three", "shares.nz::spin"] for x in s["stacks"])' "who called whom, outwards to main"
    holds shares.json 'sum(x["count"] for x in s["stacks"]) == s["kept"] == sum(int(l.rsplit(" ", 1)[1]) for l in open("shares.txt"))' "every sample in one chain, in both forms"
    ran=$((ran + 1)); python3 -I -c '
import sys, xml.dom.minidom as x
d = x.parse("shares.svg"); t = open("shares.svg").read()
sys.exit(0 if "shares.nz::three" in t and not any(w in t for w in ("<script", "href", "url(", "@import")) and len(d.getElementsByTagName("rect")) > 6 else 1)' || fail "the flame graph"
    # A C function has its own name, and a Nazm function is its caller.
    echo '#include <stdint.h>
int64_t burn(int64_t n) { volatile int64_t x = 1; for (int64_t i = 0; i < n; i++) x = x * 31 + i; return x; }' > burn.c
    printf 'extern "C" fn burn(n: Int) -> Int = "burn";\nfn call(c: ForeignCap, n: Int) -> Int ! { foreign } { burn(n) + 1 }\nfn main(c: ForeignCap) -> Int { if call(c, 400000000) == 7 { 1 } else { 0 } }\n' > burn.nz
    clang -O1 -fno-omit-frame-pointer -c burn.c -o burn.o
    "$nazm" profile burn.nz --opt-level 0 --sample --link burn.o > burn.json 2> burn.err || fail "a program with C: $(head -3 burn.err)"
    holds burn.json 'f("burn")[0] > 0.9 and f("burn.nz::call")[1] > 0.9' "a C function and who called it"
}

# A function that calls itself is in a chain many times, and in its total once.
recursion() {
    printf 'fn down(n: Int, k: Int) -> Int { if n == 0 { let mut x = 1; for i in 0..k { x = (x * 31 + i) %% 1000003; } x } else { down(n - 1, k) + 1 } }\nfn main(out: OutCap) -> Int { print(int_to_str(down(20, 300000000))); 0 }\n' > down.nz
    "$nazm" profile down.nz --sample --opt-level 0 > down.json 2> down.err || fail "recursion: $(head -3 down.err)"
    holds down.json 's["kept"] > 20 and 0.9 < f("down.nz::down")[1] <= 1 and max(x["frames"].count("down.nz::down") for x in s["stacks"]) == 21' "a function that calls itself"
}

# However a program ends, what was noted is there.
ends() {
    cat > ends.nz <<'N'
fn spin(n: Int) -> Int {
    let mut x = 1;
    for i in 0..n { x = (x * 31 + i) % 1000003; }
    x
}
extern "C" fn abort_now(n: Int) -> Int = "abort_now";
fn main(io: IoCap, c: ForeignCap) -> Int {
    let n = spin(300000000);
    if arg(0) == "exit" { exit_with(9); }
    if arg(0) == "fail" { let v = vec_new[Int](); return vec_get(v, n); }
    if arg(0) == "abort" { return abort_now(n); }
    0
}
N
    printf '#include <stdint.h>\n#include <stdlib.h>\nint64_t abort_now(int64_t n) { if (n >= 0) abort(); return 0; }\n' > abort.c
    clang -c abort.c -o abort.o
    while read -r how status; do
        "$nazm" profile ends.nz --sample --opt-level 0 --link abort.o -- "$how" > "ends.$how" 2> ends.err || fail "$how: $(head -3 ends.err)"
        holds "ends.$how" "d['exit'] in ($status,) and s['kept'] > 20 and f('ends.nz::spin')[0] > 0.9" "a program that ends by $how"
    # Windows' older C library ends it with 3.
    done <<L
return 0
exit 9
fail 2
abort $([ -z "$x" ] && echo 262 || echo 3,3221226505)
L
}

# Memory whose amounts are known: 100 MB kept in pieces of 1 KiB, each made of two halves as it grew; 200 MB thrown away as soon as made;
# one block of 50 MB, held at the end. The estimates of about 200 samples each may be off by a fifth; the one block is exact.
heap() {
    cat > heap.nz <<'N'
fn piece() -> Vec[Int] { let v = vec_new[Int](); let mut i = 0; while i < 128 { vec_push(v, i); i = i + 1; } v }
fn kept(into: Vec[Vec[Int]], n: Int) -> Int { for _ in 0..n { vec_push(into, piece()); } 0 }
fn thrown(n: Int) -> Int { let mut t = 0; for _ in 0..n { let p = piece(); t = t + vec_len(p); } t }
fn big() -> Int { let b = bytes_new(50000000); bytes_len(b) }
fn main(out: OutCap) -> Int {
    let all = vec_new[Vec[Int]]();
    kept(all, 100000);
    let t = thrown(100000);
    print(int_to_str(t + big() + vec_len(all)));
    0
}
N
    for what in held allocated; do
        "$nazm" profile heap.nz --opt-level 0 --heap $what --flame heap.svg --folded heap.txt > heap.json 2> heap.err || fail "heap: $(head -3 heap.err)"
        holds heap.json 'd["exit"] == 0 and h["lost"] == 0 and s["kept"] == 0 and h["every_bytes"] == 524288' "a profile of the heap ($what)"
        holds heap.json '80 < mb("held", "heap.nz::kept") < 125 and 160 < mb("allocated", "heap.nz::kept") < 250' "what is kept"
        holds heap.json 'mb("held", "heap.nz::thrown") < 3 and 160 < mb("allocated", "heap.nz::thrown") < 250' "what is thrown away"
        holds heap.json '49.9 < mb("held", "heap.nz::big") < 50.2 and abs(mb("held", "heap.nz::main") * 1e6 - h["most_held_bytes"]) < 1e5' "one large block, and the whole"
        holds heap.json 'any(x["frames"][-4:-1] == ["heap.nz::main", "heap.nz::kept", "heap.nz::piece"] for x in h["stacks"])' "who allocated"
        holds heap.json "sum(x['$what'] for x in h['stacks']) == sum(int(l.rsplit(' ', 1)[1]) for l in open('heap.txt'))" "the lines are of what was asked for"
        ran=$((ran + 1)); grep -q "$([ $what = held ] && echo 'What was held' || echo 'All that was allocated')" heap.svg || fail "the picture does not say what it is of"
    done
}

# Blocks made in one task and freed in another, and 48 GB in all, for which there is no room at one sample in 512 KiB: nothing is lost,
# since they come to be further apart, and what stays is still known.
busy() {
    cat > busy.nz <<'N'
fn make(c: Chan[Str], n: Int) -> Int { for _ in 0..n { chan_send_of(c, bytes_to_str(bytes_new(100000))); } 0 }
fn take(c: Chan[Str], n: Int) -> Int { let got = vec_new[Str](); for _ in 0..n { chan_recv_of(c, got); vec_pop(got); } 0 }
fn whole() -> Int { let b = bytes_new(250000); bytes_len(b) }
fn main(out: OutCap, sp: SpawnCap) -> Int {
    let c = chan_new_of[Str](8);
    let stays = bytes_new(30000000);
    scope { spawn make(c, 20000); spawn make(c, 20000); spawn take(c, 20000); spawn take(c, 20000); }
    let mut t = 0;
    for _ in 0..160000 { t = t + whole(); }
    print(int_to_str(t + bytes_len(stays)));
    0
}
N
    "$nazm" profile busy.nz --heap held > busy.json 2> busy.err || fail "busy: $(head -3 busy.err)"
    holds busy.json 'd["exit"] == 0 and h["lost"] == 0 and h["kept"] < 65536' "a long run's samples all have room"
    holds busy.json '47 < h["allocated_bytes"] / 1e9 < 49.2 and 30 <= h["most_held_bytes"] / 1e6 < 36' "what was allocated, and that it was given back"
}

refused() {
    echo 'fn main() -> Int { let x: Bool = 1; 0 }' > wrong.nz
    echo 'fn main() -> Int { 0 }' > right.nz
    while read -r status text flags; do
        ran=$((ran + 1))
        # shellcheck disable=SC2086
        said=$("$nazm" profile $flags 2>&1); got=$?
        [ $got = "$status" ] && [[ "$said" == *"$text"* ]] || fail "not refused with $status: $flags: $got $said"
    done <<'L'
5 frame right.nz --sample --backend nazm
5 possible right.nz --backend cranelift
5 possible right.nz --heap all
5 cannot right.nz --heap held --sample
1 N0300 wrong.nz
3 write right.nz --flame no/such/folder.svg
L
    # Nothing is left behind, and a plain build has nothing of this in it.
    ran=$((ran + 1)); "$nazm" build right.nz --backend llvm -o right > /dev/null 2>&1; if grep -aq NAZM_PROFILE right$x; then fail "a plain build has the sampler"; fi
}

for p in "$@"; do "$p"; done
echo "profile: $ran checks, $bad failed"
[ "$bad" = 0 ]
