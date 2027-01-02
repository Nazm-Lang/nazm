#!/usr/bin/env bash
# `nazm build --crash-reports` and `nazm crash` (`openspec/changes/finding-problems`, E): each way a program ends badly has its report, with the
# calls that led there; the program ends as it does without; and nothing it computed is in the file.
#
#   crash.sh NAZM OUT [PART]...      NAZM_PIPELINE, NAZM_NZCG and NAZM_LIBRARY as for any checkout build
set -u
[ $# -ge 2 ] || { echo "usage: crash.sh NAZM OUT [failures|faults|private|off|release|many|refused]..." >&2; exit 5; }
unset NAZM_RESULT_REPORT NAZM_CRASH_REPORT
nazm=$1; mkdir -p "$2"; out=$(cd "$2" && pwd -P); shift 2
[ $# -gt 0 ] || set -- failures faults private off release many refused
cd "$out" || exit 1
ran=0; bad=0
# Windows names a program `NAME.exe`.
x=; [ "${OS:-}" = Windows_NT ] && x=.exe
fail() { bad=$((bad + 1)); echo "FAILED: $*"; }
# A program that does not end is stopped after twenty seconds, and has ended wrongly.
run() { python3 -I -c '
import subprocess, sys
# Killed from outside: the abort of macOS blocks every signal, and an alarm with them.
try: r = subprocess.run([sys.argv[1] + sys.argv[2], *sys.argv[3:]], timeout=20).returncode
except subprocess.TimeoutExpired: r = -9
# Windows ends one by a fault with its number, of which the last byte alone would be seen.
sys.exit(128 + r % 64 if r >= 1 << 31 else r if r >= 0 else 128 - r)' "$1" "$x" "${@:2}"; }

cat > ends.c <<'C'
#include <stdlib.h>
long c_null(long x) { volatile int *p = 0; return *p + x; }
long c_wild(long x) { volatile int *p = (volatile int *)0x7123456789a0; return *p + x; }
long c_deep(long x) { volatile char b[4096]; b[x % 4096] = 1; return x < 0 ? 0 : c_deep(x + 1) + b[(x * 7) % 4096]; }
long c_abort(long x) { abort(); return x; }
C
cat > ends.nz <<'N'
extern "C" fn c_null(x: Int) -> Int = "c_null";
extern "C" fn c_wild(x: Int) -> Int = "c_wild";
extern "C" fn c_deep(x: Int) -> Int = "c_deep";
extern "C" fn c_abort(x: Int) -> Int = "c_abort";
fn at(v: Ints, i: Int) -> Int { ints_get(v, i) }
fn middle(v: Ints) -> Int { at(v, 470011) + 1 }
fn index(n: Int) -> Int { let v = ints_new(); ints_push(v, n); middle(v) + 2 }
fn deeper(n: Int) -> Int { if n < 0 { 0 } else { deeper(n + 1) + 1 } }
fn stuck(c: Chan) -> Int { let got = ints_new(); chan_recv(c, got); 0 }
fn foreign(f: ForeignCap, w: Str) -> Int {
    let r = if w == "null" { c_null(1) } else if w == "wild" { c_wild(1) } else if w == "deep" { c_deep(1) } else { c_abort(1) };
    r + 1
}
fn one(f: ForeignCap, w: Str) -> Int { if w == "index" { index(1) } else if w == "deeper" { deeper(0) } else { foreign(f, w) } }
fn both(sp: SpawnCap, f: ForeignCap, w: Str) -> Int { scope { spawn one(f, w); } 0 }
fn main(io: IoCap, sp: SpawnCap, f: ForeignCap) -> Int {
    let w = arg(0);
    if w == "fine" { return 3 }
    if w == "stuck" { let c = chan_new(1); scope { spawn stuck(c); } }
    if arg(1) == "task" { both(sp, f, w) } else { one(f, w) }
}
N
cc=$(command -v clang || command -v cc)
"$cc" -O1 -fno-omit-frame-pointer -Wno-everything -c ends.c -o ends.o || exit 1
built() { "$nazm" build "$1.nz" --backend llvm --link ends.o "${@:2}" > "$1.log" 2>&1 || { fail "$1 is not built: $(head -3 "$1.log")"; exit 1; }; }
need() { [ -x "$1$x" ] || { if [ "$1" = ends ]; then built ends --crash-reports -o ends; else built ends -o plain; fi; }; }

# `reported SCHEDULER CASE WHERE STATUS FIRST [CALL]...`: the one report there is says FIRST, its calls begin with the CALLs in order, and
# the program ended as the plain build does.
reported() {
    local how=$1 case=$2 where=$3 first=$4; shift 4
    ran=$((ran + 1)); rm -rf reports; mkdir reports
    (NAZM_SCHEDULER=$how NAZM_CRASH_REPORT=$out/reports run ./ends "$case" "$where"; exit $?) > said 2>&1; local got=$?
    (NAZM_SCHEDULER=$how run ./plain "$case" "$where"; exit $?) > plainly 2>&1; local want=$?
    # One way of C's to run out of stack is two signals on macOS: the same as far as a person is concerned.
    [ $got = $want ] || { [ "$case" = deep ] && [ $got -gt 128 ] && [ $want -gt 128 ]; } || { fail "$how $case $where: ended $got, and $want without"; return; }
    [ "$(grep '^nazm:' said)" = "$(grep '^nazm:' plainly)" ] || { fail "$how $case $where: the error is another: $(cat said)"; return; }
    set -- "$first" "$@"
    "$nazm" crash reports/ends*.json ends$x > read.txt 2>&1 || { fail "$how $case $where: not read: $(ls reports) $(cat read.txt)"; return; }
    python3 -I - "$@" <<'P' || fail "$how $case $where: $(head -12 read.txt | tr '\n' '|')"
import sys
lines = open("read.txt").read().splitlines()
calls = [x.strip() for x in lines[2:] if x.strip() != "[system]"]
sys.exit(not (lines[0].startswith(sys.argv[1]) and calls[:len(sys.argv) - 2] == sys.argv[2:]))
P
}

failures() {
    need ends; need plain
    for how in pool threads; do
        reported $how index main "error[N0405] at ends.nz:5:33" ends.nz::at ends.nz::middle ends.nz::index ends.nz::one ends.nz::main
        # A task's own calls, not those of the scope that waits for it.
        reported $how index task "error[N0405] at ends.nz:5:33" ends.nz::at ends.nz::middle ends.nz::index ends.nz::one "[task]"
        reported $how deeper task "error[N0408] at ends.nz:8:" ends.nz::deeper ends.nz::deeper
        reported $how stuck main "error[N0417]" "its calls are not known"
    done
    ran=$((ran + 1)); rm -rf reports; mkdir reports; NAZM_CRASH_REPORT=$out/reports ./ends fine > said 2>&1; [ $? = 3 ] && [ -z "$(ls reports)" ] || fail "a program that ends well wrote a report"
}

faults() {
    need ends; need plain
    for how in pool threads; do
        reported $how null main "SIGSEGV: memory was used through a null pointer" c_null ends.nz::foreign ends.nz::one ends.nz::main
        reported $how null task "SIGSEGV: memory was used through a null pointer" c_null ends.nz::foreign ends.nz::one "[task]"
        reported $how wild main "SIG" c_wild ends.nz::foreign
        reported $how abort task "SIGABRT: C code ended the program" c_abort ends.nz::foreign ends.nz::one "[task]"
        # No stack is left: the report is written on another.
        reported $how deep main "SIG" c_deep c_deep c_deep
        # A task of the pool has a stack of the runtime's own, on which Windows can do nothing once it is full.
        [ -n "$x" ] && [ $how = pool ] || reported $how deep task "SIG" c_deep c_deep c_deep
    done
}

# Nothing of the program's: not what it was given, what it computed, where it is or who runs it.
private() {
    need ends
    mkdir -p somebody reports; rm -f reports/*; cp ends$x somebody/ends$x
    ran=$((ran + 1))
    SECRET=hunter2 NAZM_CRASH_REPORT=$out/reports "$out/somebody/ends" index main password1234 > said 2>&1
    python3 -I - "$x" <<'P' || fail "the report has more than it may: $(cat reports/*.json)"
import glob, json, os, re, stat, sys
[f] = glob.glob("reports/*.json")
t = open(f).read(); d = json.loads(t)
keys = ["schema", "kind", "code", "place", "signal", "near_null", "program", "build", "system", "calls"]
ok = list(d) == keys and d["program"] == "ends" + sys.argv[1] and d["place"] == "ends.nz:5:33"
ok &= not any(x in t for x in ["470011", "hunter2", "password", "somebody", os.getcwd(), os.environ.get("USER") or os.environ.get("USERNAME") or "no one", "index", "0x"])
# Distances within the program, and nothing for what is outside it: an address would say where the system put things.
ok &= all(c is None or 0 < c < os.path.getsize("ends" + sys.argv[1]) * 4 for c in d["calls"]) and None in d["calls"]
ok &= re.fullmatch(r"[0-9a-f]{32}|[0-9a-f]{40}", d["build"]) is not None and (os.name == "nt" or stat.S_IMODE(os.stat(f).st_mode) == 0o600)
sys.exit(not ok)
P
    # A name that is not plain text is not copied as it is, and one file is never written over another.
    ran=$((ran + 1)); rm -f reports/*
    if [ -n "$x" ]; then
        cp ends$x "somebody/a'b c$x"; (cd somebody && NAZM_CRASH_REPORT=$out/reports "./a'b c" index main > ../said 2>&1)
    else
        cp ends 'somebody/a"b
c'; (cd somebody && NAZM_CRASH_REPORT=$out/reports './a"b
c' index main > ../said 2>&1)
    fi
    python3 -I -c 'import glob,json,sys; [f]=glob.glob("reports/*"); sys.exit(json.load(open(f))["program"]!="a_b_c"+sys.argv[1])' "$x" || fail "a strange name is not made plain: $(cat reports/*)"
}

off() {
    need ends; need plain
    ran=$((ran + 1)); rm -rf reports; mkdir reports; (cd reports && ../ends index main > ../said 2>&1; ../plain index main > /dev/null 2>&1); [ -z "$(ls reports)" ] || fail "a report without being asked"
    ran=$((ran + 1)); NAZM_CRASH_REPORT=$out/reports ./plain index main > said 2>&1; [ -z "$(ls reports)" ] || fail "a plain build wrote a report"
    ran=$((ran + 1)); if grep -aq NAZM_CRASH_REPORT plain$x; then fail "a plain build has the reports in it"; fi
    # A folder that is not there, or may not be written: the program ends as always.
    ran=$((ran + 1)); NAZM_CRASH_REPORT=$out/no/such ./ends index main > said 2>&1; [ $? = 2 ] && grep -q N0405 said || fail "no folder for the report: $(cat said)"
    ran=$((ran + 1)); NAZM_CRASH_REPORT='' ./ends index main > said 2>&1; [ $? = 2 ] || fail "an empty name for the folder"
}

# A release build keeps no names: the file beside it has them, and is the same build.
release() {
    # No release build is made for Windows yet.
    [ -z "$x" ] || return 0
    rm -rf reports; mkdir reports; built ends --crash-reports --release -o shipped
    ran=$((ran + 1)); NAZM_CRASH_REPORT=$out/reports ./shipped index main > said 2>&1; [ $? = 2 ] || fail "a release build ended otherwise: $(cat said)"
    ran=$((ran + 1)); "$nazm" crash reports/shipped-*.json shipped.symbols > read.txt 2>&1 && grep -q '^  ends.nz::main$' read.txt || fail "the symbols do not name it: $(cat read.txt)"
    ran=$((ran + 1)); "$nazm" crash reports/shipped-*.json shipped > read.txt 2>&1 && grep -q 'ends.nz::one' read.txt && fail "the shipped program has names: $(cat read.txt)"
    # Another build is refused, never read wrongly.
    need plain
    ran=$((ran + 1)); "$nazm" crash reports/shipped-*.json plain > read.txt 2>&1; [ $? = 1 ] && grep -q 'is not the build' read.txt || fail "another build is taken: $(cat read.txt)"
}

# Tasks that fail at once: one report, whole.
many() {
    cat > many.nz <<'N'
fn bad(n: Int) -> Int { let v = ints_new(); ints_push(v, n); ints_get(v, n + 1) }
fn main(sp: SpawnCap) -> Int { scope { for i in 0..64 { spawn bad(i); } } 0 }
N
    built many --crash-reports -o many
    for how in pool threads; do
        ran=$((ran + 1)); rm -rf reports; mkdir reports
        for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do NAZM_SCHEDULER=$how NAZM_CRASH_REPORT=$out/reports run ./many > /dev/null 2>&1; done
        python3 -I -c 'import glob,json,sys; d=[json.load(open(f)) for f in glob.glob("reports/*")]; sys.exit(not (len(d)==20 and all(x["code"]=="N0405" and len(x["calls"])>2 for x in d)))' || fail "64 failures at once ($how): $(ls reports | wc -l) reports"
    done
}

refused() {
    echo 'fn main() -> Int { 0 }' > right.nz; echo '{"schema":"other"}' > other.json; echo 'not' > not.json; : > empty
    while read -r status text flags; do
        ran=$((ran + 1))
        # shellcheck disable=SC2086
        said=$("$nazm" $flags 2>&1); got=$?
        [ $got = "$status" ] && [[ "$said" == *"$text"* ]] || fail "not refused with $status: $flags: $got $said"
    done <<'L'
5 llvm build right.nz --crash-reports --backend cranelift -o no
5 cannot build right.nz --crash-reports --lib -o no
5 macOS build right.nz --crash-reports --target aarch64-unknown-none -o no
1 schema crash other.json empty
1 JSON crash not.json empty
3 read crash none.json empty
L
}

for p in "$@"; do "$p"; done
echo "crash: $ran checks, $bad failed"
[ "$bad" = 0 ]
