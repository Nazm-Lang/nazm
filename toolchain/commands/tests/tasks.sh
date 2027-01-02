#!/usr/bin/env bash
# `nazm build --tasks-on-signal` (`openspec/changes/finding-problems`, C): what a running program's tasks do, asked by `SIGQUIT` or Windows'
# `Ctrl-Break`, against programs whose tasks are known.
#
#   tasks.sh NAZM OUT [PART]...      NAZM_PIPELINE, NAZM_NZCG and NAZM_LIBRARY as for any checkout build
set -u
[ $# -ge 2 ] || { echo "usage: tasks.sh NAZM OUT [list|many|storm|alone|ignored|late|refused]..." >&2; exit 5; }
unset NAZM_RESULT_REPORT
nazm=$1; mkdir -p "$2"; out=$(cd "$2" && pwd -P); shift 2
[ $# -gt 0 ] || set -- list many storm alone ignored late refused
cd "$out" || exit 1
ran=0; bad=0
# Windows names a program `NAME.exe`.
x=; [ "${OS:-}" = Windows_NT ] && x=.exe
# How a program is started so that it may be asked, and the asking.
cat > asking.py <<'P'
import os, signal, subprocess
windows = os.name == "nt"
ask = signal.CTRL_BREAK_EVENT if windows else signal.SIGQUIT
def started(prog, **more):
    if windows: more["creationflags"] = subprocess.CREATE_NEW_PROCESS_GROUP
    return subprocess.Popen([os.path.abspath(prog) + (".exe" if windows else "")], text=True, **more)
P
fail() { bad=$((bad + 1)); echo "FAILED: $*"; }
built() { "$nazm" build "$1.nz" --backend llvm --tasks-on-signal -o "$1" > "$1.log" 2>&1 || { fail "$1 is not built: $(head -3 "$1.log")"; return 1; }; }
# `asked PROGRAM EXPRESSION WHAT [NAME=VALUE]...`: the program started, asked until the expression holds of its last list `t`, ten
# seconds at most, then sent a line, which ends it. `t` is the list's lines, `n` its count, `out` what the program printed, `code` how
# it ended.
asked() {
    ran=$((ran + 1))
    python3 -I - "$@" <<'P' || fail "$3"
import os, subprocess, sys, time, re
sys.path.insert(0, os.getcwd())
from asking import ask, started
prog, expr, what = sys.argv[1:4]
err = open(prog + ".err", "w+")
p = started(prog, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=err, env={**os.environ, **dict(a.split("=", 1) for a in sys.argv[4:])})
p.stdout.readline()
end = time.time() + 10
ok = False; t = []
while time.time() < end and p.poll() is None and not ok:
    time.sleep(0.1)
    p.send_signal(ask)
    time.sleep(0.1)
    lists = open(prog + ".err").read().split("nazm: ")[1:]
    if not lists: continue
    t = lists[-1].splitlines()
    n = int(t[0].split()[0])
    ok = bool(eval(expr))
try: p.stdin.write("go\n"); p.stdin.close()
except OSError: pass
try: code = p.wait(20)
except subprocess.TimeoutExpired: p.kill(); print("does not end"); sys.exit(1)
if code != 0 or p.stdout.read() != "done\n" or not ok:
    print(f"  ended {code}; the last list:", *t, sep="\n  ")
    sys.exit(1)
P
}

# Each kind of wait, and a task that computes; on the pool and on threads.
list() {
    cat > list.nz <<'N'
use "@std/io";
fn told(io: IoCap) -> Int { match io_stdin_read_all(io) { Ok(_) => 0, Err(_) => 1 } }
fn take(c: Chan) -> Int { let got = ints_new(); chan_recv(c, got); ints_get(got, 0) }
fn nap(tm: TimeCap, stop: Atomic) -> Int { while atomic_load(stop) == 0 { time_sleep_ms(300); } 0 }
fn busy(e: Chan, stop: Atomic) -> Int { let mut x = 1 + take(e); while atomic_load(stop) == 0 { x = (x * 31 + 7) % 1000003; } x }
fn ended() -> Int { 1 }
fn main(io: IoCap, tm: TimeCap, sp: SpawnCap) -> Int {
    let c = chan_new(4);
    let d = chan_new(4);
    let e = chan_new(4);
    let stop = atomic_new(0);
    print("begun\n");
    scope {
        for _ in 0..5 { spawn take(c); }
        spawn take(d);
        spawn nap(tm, stop);
        spawn busy(e, stop);
        for _ in 0..3 { spawn ended(); }
        // `busy` has waited, and goes on.
        time_sleep_ms(50);
        chan_send(e, 1);
        told(io);
        atomic_store(stop, 1);
        for i in 0..5 { chan_send(c, i); }
        chan_send(d, 1);
    }
    print("done\n");
    0
}
N
    built list || return
    local want='n == 8 and any(re.fullmatch(r"  6 of list.nz::take: receives from a channel at list.nz:3:\d+, the longest for \d+\.\d s", x) for x in t) and "  list.nz::busy: runs, is about to, or is in a call to the system" in t and "list.nz::ended" not in " ".join(t)'
    asked list "$want and any(x.startswith('  list.nz::nap: waits until a set time, for 0.') for x in t)" "the tasks of a pool are not listed" NAZM_WORKERS=3
    asked list "$want" "the tasks on threads are not listed" NAZM_SCHEDULER=threads
    # The time is since the wait began, and grows.
    asked list 'any(re.search(r"take: .* for [2-9]\.\d s", x) for x in t)' "a wait does not grow longer"
    # `main` is on the list, and is no task.
    cat > scope.nz <<'N'
use "@std/io";
fn told(io: IoCap) -> Int { match io_stdin_read_all(io) { Ok(_) => 0, Err(_) => 1 } }
fn line(io: IoCap) -> Int { told(io); 0 }
fn main(io: IoCap, sp: SpawnCap) -> Int { print("begun\n"); scope { spawn line(io); } print("done\n"); 0 }
N
    built scope && asked scope 'n == 1 and any(re.match(r"  main: waits for its scope.s tasks at scope.nz:4:\d+, for ", x) for x in t) and any("scope.nz::line: " in x for x in t)' "\`main\` is not listed"
}

# More tasks than lines: one line says how many, and those that wait to start are told apart.
many() {
    cat > many.nz <<'N'
use "@std/io";
fn told(io: IoCap) -> Int { match io_stdin_read_all(io) { Ok(_) => 0, Err(_) => 1 } }
fn take(c: Chan) -> Int { let got = ints_new(); chan_recv(c, got); 0 }
fn busy(stop: Atomic) -> Int { let mut x = 1; while atomic_load(stop) == 0 { x = (x * 31 + 7) % 1000003; } x }
fn main(io: IoCap, sp: SpawnCap) -> Int {
    let c = chan_new(4);
    print("begun\n");
    scope { for _ in 0..3000 { spawn take(c); } told(io); chan_close(c); }
    print("done\n");
    0
}
N
    built many && asked many 'n == 3000 and len(t) == 3 and any(x.startswith("  3000 of many.nz::take: receives from a channel") for x in t)' "3000 tasks are not one line"
}

# Asked while tasks begin and end by the thousand: no list is torn, and the program ends as it does unasked.
storm() {
    cat > storm.nz <<'N'
fn one(c: Chan, n: Int) -> Int { chan_send(c, n); 1 }
fn round(sp: SpawnCap) -> Int { let c = chan_new(2); let got = ints_new(); scope { for i in 0..50 { spawn one(c, i); } for _ in 0..50 { chan_recv(c, got); } } ints_len(got) }
fn main(io: IoCap, sp: SpawnCap) -> Int {
    print("begun\n");
    let mut all = 0;
    for _ in 0..4000 { all += round(sp); }
    print(if all == 200000 { "done\n" } else { "lost\n" });
    0
}
N
    built storm || return
    for how in pool threads; do
        ran=$((ran + 1))
        NAZM_SCHEDULER=$how python3 -I - <<'P' || fail "asked while tasks come and go ($how)"
import os, re, subprocess, sys, time
sys.path.insert(0, os.getcwd())
from asking import ask, started
err = open("storm.err", "w+")
p = started("storm", stdout=subprocess.PIPE, stderr=err)
p.stdout.readline()
while p.poll() is None: p.send_signal(ask); time.sleep(0.002)
said = open("storm.err").read().splitlines()
known = re.compile(r"nazm: \d+ tasks have started and not ended|  (\d+ of )?(main|storm\.nz::one): [a-z][^:]*( at storm\.nz:\d+:\d+)?(, (the longest )?for \d+\.\d s)?|  \d+ not yet started")
wrong = [x for x in said if not known.fullmatch(x)]
if p.returncode != 0 or p.stdout.read() != "done\n" or len(said) < 20 or wrong: print("  ended", p.returncode, len(said), "lines;", *wrong[:3]); sys.exit(1)
P
    done
}

# A program without tasks; and without the option the signal ends the program.
alone() {
    printf 'use "@std/io";\nfn main(io: IoCap) -> Int { print("begun\\n"); io_stdin_read_all(io); print("done\\n"); 0 }\n' > alone.nz
    built alone && asked alone 'n == 0 and t[1].startswith("  main: ")' "a program without tasks does not answer"
    ran=$((ran + 1)); "$nazm" build alone.nz --backend llvm -o plain > /dev/null 2>&1
    python3 -I - <<'P' || fail "without the option the signal does not end the program"
import os, signal, subprocess, sys
sys.path.insert(0, os.getcwd())
from asking import ask, started, windows
p = started("plain", stdin=subprocess.PIPE, stdout=subprocess.PIPE, **({} if windows else {"preexec_fn": lambda: signal.signal(ask, signal.SIG_DFL)}))
p.stdout.readline(); p.send_signal(ask); sys.exit(p.wait(10) != (0xC000013A if windows else -ask))
P
    ran=$((ran + 1)); if grep -aq 'started and not ended' plain$x; then fail "a plain build has the list"; fi
}

# Started by a shell that has it ignore the signal, as one does for what it runs in the background.
ignored() {
    [ -z "$x" ] || return 0
    printf 'use "@std/io";\nfn main(io: IoCap) -> Int { print("begun\\n"); io_stdin_read_all(io); print("done\\n"); 0 }\n' > ignored.nz
    built ignored && (trap '' QUIT; asked ignored 'n == 0' "the signal is not taken where it was ignored"; [ "$bad" = 0 ]) || bad=$((bad + 1)); ran=$((ran + 1))
}

# A task that sleeps wakes when it is due though another computes on its worker; where the system has tasks interrupted (macOS).
late() {
    [ "$(uname)" = Darwin ] || return 0
    cat > late.nz <<'N'
fn nap(tm: TimeCap, from: Int, woke: Atomic) -> Int { time_sleep_ms(100); atomic_store(woke, (time_now_ns() - from) / 1000000); 0 }
fn busy(a: Atomic, n: Int) -> Int { let mut x = 1; let mut i = 0; while i < n { x = (x * 31 + 7) % 1000003; i += 1; } atomic_store(a, x); x }
fn main(tm: TimeCap, sp: SpawnCap, out: OutCap) -> Int {
    let t = time_now_ns();
    let woke = atomic_new(0);
    let sum = atomic_new(0);
    scope { spawn nap(tm, t, woke); spawn busy(sum, 400000000); spawn busy(sum, 400000000); }
    let all = (time_now_ns() - t) / 1000000;
    print(f"{atomic_load(woke)} {all}\n");
    0
}
N
    ran=$((ran + 1)); "$nazm" build late.nz --backend llvm --opt-level 2 -o late > late.log 2>&1 || { fail "late is not built"; return; }
    # One worker that computes and one more: whichever the sleeper is on, it is done well before the computing is.
    read -r woke all <<< "$(NAZM_WORKERS=2 ./late)"
    [ "${woke:-9999}" -lt $((all * 2 / 3)) ] || fail "a sleeper of 100 ms woke after $woke ms of $all"
}

refused() {
    echo 'fn main() -> Int { 0 }' > right.nz
    while read -r status text flags; do
        ran=$((ran + 1))
        # shellcheck disable=SC2086
        said=$("$nazm" build right.nz --tasks-on-signal $flags -o no 2>&1); got=$?
        [ $got = "$status" ] && [[ "$said" == *"$text"* ]] || fail "not refused with $status: $flags: $got $said"
    done <<'L'
5 llvm --backend cranelift
5 cannot --lib
5 macOS --backend llvm --target aarch64-unknown-none
L
}

for p in "$@"; do "$p"; done
echo "tasks: $ran checks, $bad failed"
[ "$bad" = 0 ]
