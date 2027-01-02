#!/usr/bin/env bash
# `nazm build --sanitize` (`openspec/changes/testing`, F): faults of a program's C are reported, a correct program is quiet, and
# Nazm's own runtime is checked with it. macOS and Linux, where `clang` has the sanitizers' runtimes.
#
#   sanitize.sh NAZM OUT [PART]...     NAZM_PIPELINE, NAZM_NZCG and NAZM_LIBRARY as for any checkout build
#   SANITIZE_JOBS=N                    `runtime`'s programs at once, 3 unless said
#   SANITIZE_SHARE=K/N                 `runtime`'s K-th of N equal shares, all unless said
#
# `runtime` is every program of the compatibility and the scheduler suites under `address` and `thread`: minutes, so it is not among
# the parts run by default. Nothing outside OUT is written.
set -u
[ $# -ge 2 ] || { echo "usage: sanitize.sh NAZM OUT [faults|quiet|seen|refused|starved|runtime]..." >&2; exit 5; }
case $(uname -s) in Darwin | Linux) ;; *) echo "skipped: macOS and Linux only"; exit 0 ;; esac
unset NAZM_RESULT_REPORT
root=$(cd "$(dirname "$0")/../../.." && pwd -P)
nazm=$1; mkdir -p "$2"; out=$(cd "$2" && pwd -P); shift 2
[ $# -gt 0 ] || set -- faults quiet seen refused starved
cd "$out" || exit 1
echo 'int main(void) { return 0; }' > probe.c
for k in address thread undefined; do
    if ! clang -fsanitize=$k probe.c -o probe 2> probe.err; then echo "skipped: this clang links no -fsanitize=$k: $(head -1 probe.err)"; exit 0; fi
done
ran=0; bad=0
fail() { bad=$((bad + 1)); echo "FAILED: $*"; }

cat > c.c <<'C'
#include <limits.h>
#include <sched.h>
#include <stdint.h>
#include <stdlib.h>
static int64_t shared, here;
int64_t good(int64_t n) { int64_t *p = malloc(8 * n), s = 0; for (int64_t i = 0; i < n; i++) { p[i] = i; s += p[i]; } free(p); return s; }
int64_t outside(int64_t n) { volatile int64_t *p = malloc(8 * n); p[n] = 1; free((void *)p); return 0; }
int64_t after(int64_t n) { volatile int64_t *p = malloc(8 * n); p[0] = 3; free((void *)p); return p[0]; }
// Both tasks are here before either goes on: an order that says nothing about `shared`.
int64_t races(int64_t n) { __atomic_fetch_add(&here, 1, __ATOMIC_RELAXED); while (__atomic_load_n(&here, __ATOMIC_RELAXED) < 2) sched_yield(); for (int64_t i = 0; i < n; i++) shared++; return shared; }
int64_t wraps(int64_t n) { volatile int x = INT_MAX; return x + (int)n; }
C
# `calls FUNCTION KIND`: a program of two tasks that call it, built with its C under KIND and run; what it wrote is in `said`.
said=""
calls() {
    printf 'extern "C" fn %s(n: Int) -> Int = "%s";\nfn work(c: ForeignCap, n: Int) -> Int ! { foreign } { %s(n) }\nfn main(c: ForeignCap, sp: SpawnCap) -> Int {\n    scope { spawn work(c, 1000); spawn work(c, 1000); }\n    0\n}\n' "$1" "$1" "$1" > "$1.nz"
    clang -g -c "-fsanitize=$2" c.c -o "c.$2.o" || fail "the C of $1"
    "$nazm" build "$1.nz" --sanitize "$2" --link "c.$2.o" -o "$1.$2" > build.log 2>&1 || { fail "$1 does not build with $2"; cat build.log; }
    said=$("./$1.$2" 2>&1)
}

faults() {
    while read -r f kind text; do
        ran=$((ran + 1)); calls "$f" "$kind"
        [[ "$said" == *"$text"* ]] || { fail "$f: no \`$text\` under $kind"; printf '%s\n' "$said" | head -10; }
    done <<'L'
outside address heap-buffer-overflow
after address heap-use-after-free
races thread data race
wraps undefined signed integer overflow
L
}

quiet() {
    for kind in address thread undefined; do
        ran=$((ran + 1)); calls good $kind
        [ "$said" = "" ] || { fail "a correct program is reported by $kind"; printf '%s\n' "$said" | head -10; }
    done
}

# `planted KIND TEXT EDIT`: a program of two tasks that share a string, quiet under KIND; and with its runtime's text changed by EDIT,
# a fault of the runtime's own, one that is reported as TEXT.
planted() {
    local kind=$1 text=$2 edit=$3 libs=
    (cd seen && "$nazm" build p.nz --no-cache --emit-ir --sanitize "$kind" -o "$kind" > build.log 2>&1) || fail "the program does not build with $kind"
    ran=$((ran + 2))
    [ "$("./seen/$kind" 2>&1)" = a5 ] || fail "two tasks that share a string are reported by $kind"
    cp "seen/$kind.runtime.ll" seen/before
    perl -0pi -e "$edit" "seen/$kind.runtime.ll"
    cmp -s seen/before "seen/$kind.runtime.ll" && fail "nothing was planted for $kind"
    [ "$(uname -s)" = Linux ] && libs="-lm -lpthread"
    # shellcheck disable=SC2086
    clang "-fsanitize=$kind" -Wno-override-module seen/"$kind".*.ll -o "seen/$kind-planted" $libs 2> seen/link.log || { fail "the changed runtime does not link"; head -5 seen/link.log; }
    said=$("./seen/$kind-planted" 2>&1)
    [[ "$said" == *"$text"* ]] || fail "a fault in the runtime is not seen by $kind"
}
# The checks look into the runtime too: the count of a string's owners made a plain addition, and a string read once it is freed.
seen() {
    mkdir -p seen; printf 'fn w(s: Str, n: Int) -> Int { let v = vec_new[Str](); for i in 0..n { vec_push(v, s); } vec_len(v) }\nfn main(io: IoCap, sp: SpawnCap) -> Int {\n    let s = str_concat("a", int_to_str(5));\n    scope { spawn w(s, 50000); spawn w(s, 50000); }\n    print(s);\n    0\n}\n' > seen/p.nz
    # shellcheck disable=SC2016
    planted thread 'data race' 's/(define hidden void \@nz\.str_retain.*?)%old = atomicrmw add ptr %b, i64 1 monotonic/$1%old = load i64, ptr %b\n  %nw = add i64 %old, 1\n  store i64 %nw, ptr %b/s'
    # shellcheck disable=SC2016
    planted address heap-use-after-free 's/(define hidden void \@nz\.str_release.*?call void \@[a-z_.]*free\(ptr %b\))/$1\n  %again = load volatile i64, ptr %b/s'
}

refused() {
    echo 'fn main() -> Int { 0 }' > r.nz
    while read -r text flags; do
        ran=$((ran + 1))
        # shellcheck disable=SC2086
        if said=$("$nazm" build r.nz -o r $flags 2>&1) || [[ "$said" != *"$text"* ]]; then fail "not refused: $flags"; printf '%s\n' "$said" | head -5; fi
    done <<'L'
--release --sanitize address --release
--sanitize --sanitize memory
llvm --sanitize address --backend nazm
machine --sanitize address --target x86_64-pc-windows-gnu
L
}

# A system with no thread left when the runtime starts the one that waits for other programs' output: the program goes on once there is one, and
# ends and says why if there never is. Before 2027-01-02 it waited for ever.
starved() {
    local n want said
    mkdir -p starved
    cat > starved/starve.c <<'C'
#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <pthread.h>
#include <stdlib.h>
/* The runtime's waiting thread alone is made without attributes: the first STARVE of its starts are refused, as by a system with no thread left. */
int pthread_create(pthread_t *t, const pthread_attr_t *a, void *(*f)(void *), void *x) {
    static int (*real)(pthread_t *, const pthread_attr_t *, void *(*)(void *), void *);
    static int refused;
    if (!real) real = (int (*)(pthread_t *, const pthread_attr_t *, void *(*)(void *), void *))dlsym(RTLD_NEXT, "pthread_create");
    if (!a && refused < atoi(getenv("STARVE"))) { refused++; return EAGAIN; }
    return real(t, a, f, x);
}
long c_zero(long x) { return x * 0; }
C
    cat > starved/s.nz <<'N'
use "@std/process"
extern "C" fn c_zero(x: Int) -> Int = "c_zero";
fn main(io: IoCap, sp: SpawnCap, f: ForeignCap, p: ProcessCap) -> Int {
    let args = strs_new();
    // One that answered at once could be read without waiting, and no thread asked for.
    strs_push(args, "-c"); strs_push(args, "sleep 0.5; echo said");
    match process_run(p, sp, "/bin/sh", args, bytes_from_str("")) {
        Ok(r) => print(r.stdout),
        Err(e) => print("no answer\n"),
    }
    c_zero(1)
}
N
    clang -O1 -c starved/starve.c -o starved/starve.o && "$nazm" build starved/s.nz --backend llvm --link starved/starve.o --no-cache -o starved/s > starved/b.log 2>&1 || { ran=$((ran + 1)); fail "starved: not built: $(tail -2 starved/b.log)"; return; }
    while read -r n want; do
        ran=$((ran + 1)); said=$(STARVE=$n perl -e 'alarm 120; exec @ARGV' starved/s < /dev/null 2>&1; echo "$?")
        [[ "${said//$'\n'/ }" == $want ]] || fail "starved of its thread $n times: $said"
    done <<'W'
0 said 0
3 said 0
100000 nazm: error*N0404*the thread that waits*could not be started 2
W
}

# One program of a suite, built. All are before any runs: a sanitized program has a system thread for each task, hundreds in some, and a
# compiler beside it can find none left for its own.
made() {
    local kind=$1 f=$2 dir
    dir="$out/p.$kind.$(echo "${f#"$root/"}" | tr '/' '_')"; rm -rf "$dir"; mkdir "$dir"
    (cd "$(dirname "$f")" && perl -e 'alarm 120; exec @ARGV' "$nazm" build "$f" --no-cache --sanitize "$kind" -o "$dir/x") > "$dir/build" 2>&1 || touch "$dir/not"
}
# Run for at most 40 s, and what a sanitizer said of it.
program() {
    local kind=$1 f=$2 dir name said
    name=$(echo "${f#"$root/"}" | tr '/' '_'); dir="$out/p.$kind.$name"
    if [ -e "$dir/not" ]; then
        # A program the checker refuses is a case of its own; any other failure is this option's.
        if grep -q '^error\[' "$dir/build"; then echo "refused $kind $name"; else echo "FAILED $kind $name: $(grep -m1 '^nazm:' "$dir/build")"; fi
    else
        (cd "$dir" && perl -e 'alarm 40; exec @ARGV' ./x < /dev/null > said 2>&1)
        # Its own tasks found no thread, beside the programs run with it: it is run again by itself, and judged then.
        if [ "${3:-}" != alone ] && grep -a -q 'error\[N0404\]' "$dir/said"; then echo "$kind $f" >> "$out/again"; return; fi
        said=$(grep -a 'SUMMARY: ' "$dir/said" | head -1)
        # One that wants more threads than the limit even so has ended as it should, leaving those it had.
        if [[ "$said" == *'thread leak'* ]] && grep -a -q 'error\[N0404\]' "$dir/said"; then said=; fi
        if [ -n "$said" ]; then echo "FAILED $kind $name: $said"; else echo "quiet $kind $name"; fi
    fi
    rm -rf "$dir"
}
runtime() {
    local d m kind
    for d in "$root"/toolchain/commands/tests/sched/cases/*/; do
        m=$(awk '$1 == "main" { print $2 }' "$d/case"); [ -f "$d$m" ] && echo "$d$m"
    done > programs
    ls "$root"/tests/compat/v1/run/*.nz >> programs
    export -f made program; export out root nazm
    local share=${SANITIZE_SHARE:-1/1}
    for kind in address thread; do sed "s#^#$kind #" programs; done | awk -v k="${share%/*}" -v n="${share#*/}" 'NR % n == k % n' > runs
    [ -s runs ] || { fail "no such share: $share"; return; }
    xargs -P "${SANITIZE_JOBS:-3}" -I{} bash -c "made {}" < runs > /dev/null 2>&1
    : > again
    # A million tasks would be as many system threads, and the machine's end: two thousand are enough to see a race. (Root has no such limit.)
    if [ "$(uname -s)" = Linux ] && [ "$(id -u)" != 0 ]; then ulimit -S -u 2000; fi
    xargs -P "${SANITIZE_JOBS:-3}" -I{} bash -c "program {}" < runs > runtime.log 2> /dev/null
    while read -r kind f; do program "$kind" "$f" alone; done < again >> runtime.log 2> /dev/null
    grep '^FAILED' runtime.log
    ran=$((ran + $(wc -l < runtime.log))); bad=$((bad + $(grep -c '^FAILED' runtime.log)))
    echo "runtime: $(grep -c '^quiet' runtime.log) quiet, $(grep -c '^refused' runtime.log) refused by the checker, $(grep -c '^FAILED' runtime.log) reported, of $(wc -l < runs | tr -d ' ') runs, a program under one of two sanitizers each (share $share), $(wc -l < again | tr -d ' ') of them run again alone"
    [ "$(wc -l < runtime.log)" -eq "$(wc -l < runs)" ] || fail "not every program was run"
}

for p in "$@"; do "$p"; done
echo "sanitize: $ran checks, $bad failed"
[ "$bad" = 0 ]
