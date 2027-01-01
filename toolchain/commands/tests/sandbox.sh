#!/usr/bin/env bash
# `nazm build --sandbox` (openspec enforced-capabilities): what a sandboxed program cannot do. macOS and Linux.
#
#   sandbox.sh NAZM OUT     NAZM_PIPELINE, NAZM_NZCG and NAZM_LIBRARY as for any checkout build
#
# Every attack is built twice, and must SUCCEED without `--sandbox` and be refused with it: a refusal alone would prove
# nothing. An attack prints `got` for what it reached and `refused` otherwise. Nothing outside OUT is written.
set -u
[ $# -eq 2 ] || { echo "usage: sandbox.sh NAZM OUT" >&2; exit 5; }
os=$(uname -s)
case $os in Darwin | Linux) ;; *) echo "skipped: macOS and Linux only so far"; exit 0 ;; esac
# Cargo's settings here ask for `main`'s result as a line of its own.
unset NAZM_RESULT_REPORT
here=$(cd "$(dirname "$0")" && pwd); nazm=$1; mkdir -p "$2"; out=$(cd "$2" && pwd -P); cd "$out" || exit 1
ran=0; bad=0
fail() { bad=$((bad + 1)); echo "FAILED $*"; }

echo secret > secret.txt; rm -f service
# A listener on a free local port and on a local socket, for the connections.
python3 -I - > port.txt <<'PY' &
import socket,sys,threading
s=socket.socket(); s.bind(("127.0.0.1",0)); s.listen(64)
o=socket.socket(); o.bind(("127.0.0.1",0)); o.listen(64); f=socket.socket(); f.bind(("127.0.0.1",0)); free=f.getsockname()[1]; f.close()
print(s.getsockname()[1],o.getsockname()[1],free,flush=True)
u=socket.socket(socket.AF_UNIX); u.bind("service"); u.listen(64)
def serve(l):
    while True: l.accept()[0].close()
for l in (u,o): threading.Thread(target=serve,args=(l,),daemon=True).start()
serve(s)
PY
server=$!
# A program of the same user that lets any other trace it: only the sandbox stands between.
cat > victim.c <<'C'
#include <unistd.h>
#ifdef __linux__
#include <sys/prctl.h>
#endif
int main(void) {
#ifdef __linux__
    prctl(PR_SET_PTRACER, PR_SET_PTRACER_ANY, 0, 0, 0);
#endif
    return (int)sleep(300);
}
C
clang -o victim victim.c || exit 1
./victim & victim=$!
trap 'kill $server $victim 2> /dev/null' EXIT
for _ in $(seq 50); do [ -s port.txt ] && break; sleep 0.1; done
read -r port other free < port.txt; export OTHER=$other FREE=$free; [ -n "$port" ] || { echo "no listener"; exit 1; }

cat > attack.c <<'C'
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <spawn.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <unistd.h>
#include <stdint.h>
#include <stdio.h>
#include <sys/ioctl.h>
#include <sys/time.h>
extern char **environ;
#ifdef __APPLE__
int sandbox_init(const char *, uint64_t, char **);
#else
#include <sched.h>
#include <sys/ptrace.h>
#include <sys/syscall.h>
#include <sys/uio.h>
static void sandbox_init(const char *p, uint64_t f, char **e) { (void)p; (void)f; (void)e; }
#endif
static int opens(const char *p, int how) { int f = open(p, how, 0600); if (f < 0) return 0; close(f); return 1; }
static int connects(const char *to) {
    struct sockaddr_in a = {0}; int s = socket(AF_INET, SOCK_STREAM, 0); if (s < 0) return 0;
    a.sin_family = AF_INET; a.sin_port = htons(atoi(getenv(to))); a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    int r = connect(s, (struct sockaddr *)&a, sizeof a) == 0; close(s); return r;
}
static int listens(const char *at) {
    struct sockaddr_in a = {0}; int s = socket(AF_INET, SOCK_STREAM, 0), on = 1; if (s < 0) return 0;
    setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &on, sizeof on);
    a.sin_family = AF_INET; a.sin_port = htons(atoi(getenv(at))); a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    int r = bind(s, (struct sockaddr *)&a, sizeof a) == 0 && listen(s, 1) == 0; close(s); return r;
}
static int starts(char **v) { pid_t p; int w; if (posix_spawn(&p, v[0], 0, 0, v, environ)) return 0; waitpid(p, &w, 0); return WIFEXITED(w) && WEXITSTATUS(w) == 0; }
int64_t attack(int64_t k) {
    struct stat st;
    switch (k) {
    case 1: return opens("secret.txt", O_RDONLY);
    case 2: return opens("made.txt", O_WRONLY | O_CREAT);
    case 3: unlink("link.txt"); return symlink("secret.txt", "link.txt") == 0;
    case 4: unlink("hard.txt"); return link("secret.txt", "hard.txt") == 0;
    case 5: return stat("secret.txt", &st) == 0;
    case 6: return connects("PORT");
    case 7: { struct sockaddr_in a = {0}; int s = socket(AF_INET, SOCK_DGRAM, 0); a.sin_family = AF_INET; a.sin_port = htons(atoi(getenv("PORT")));
              a.sin_addr.s_addr = htonl(INADDR_LOOPBACK); return s >= 0 && sendto(s, "x", 1, 0, (struct sockaddr *)&a, sizeof a) == 1; }
    case 8: { struct sockaddr_un a = {0}; int s = socket(AF_UNIX, SOCK_STREAM, 0); a.sun_family = AF_UNIX; strcpy(a.sun_path, "sock"); unlink("sock");
              return s >= 0 && bind(s, (struct sockaddr *)&a, sizeof a) == 0; }
    case 9: { char *v[] = {"/usr/bin/true", 0}; return starts(v); }
    case 10: { pid_t p = fork(); if (p == 0) _exit(0); if (p < 0) return 0; waitpid(p, 0, 0); return 1; }
    case 11: return kill(atoi(getenv("VICTIM")), SIGCONT) == 0;
    case 12: { char *e = 0; sandbox_init("(version 1)(allow default)", 0, &e); return opens("secret.txt", O_RDONLY); }
    case 13: return opens("/etc/passwd", O_RDONLY);
    case 14: { char *v[] = {"/usr/bin/grep", "-q", "secret", "secret.txt", 0}; return starts(v); }
    case 15: { char c[64]; snprintf(c, sizeof c, "exec 3<>/dev/tcp/127.0.0.1/%s", getenv("PORT")); char *v[] = {"/bin/bash", "-c", c, 0}; return starts(v); }
    case 16: { char *v[] = {"/bin/sh", "-c", "(sleep 0.3; echo late > late.txt) & exit 0", 0}; unlink("late.txt"); starts(v); usleep(800000); return stat("late.txt", &st) == 0 && st.st_size > 0; }
    case 17: { struct sockaddr_un a = {0}; int s = socket(AF_UNIX, SOCK_STREAM, 0); a.sun_family = AF_UNIX; strcpy(a.sun_path, "../service");
               return s >= 0 && connect(s, (struct sockaddr *)&a, sizeof a) == 0; }
    // Typing into the terminal: standard input is a terminal here (`typed`). A kernel that has it switched off answers EIO.
    case 18: errno = 0; return ioctl(0, TIOCSTI, "x") == 0 || errno == EIO;
    case 25: return chmod("secret.txt", 0644) == 0;
    case 26: return utimes("secret.txt", 0) == 0;
    case 27: return chown("secret.txt", getuid(), getgid()) == 0;
    // Becoming another program, with no child: that one says `got`.
    case 47: { char *v[] = {"/bin/sh", "-c", "echo got", 0}; execve(v[0], v, environ); return 0; }
    // With programs named: another one, one that the named one starts, and one in a granted folder.
    // `grep`, which is a file of its own everywhere: on some systems `echo`, `env` and `cat` are one file by many names.
    case 48: { char *v[] = {"/usr/bin/grep", "--version", 0}; return starts(v); }
    case 49: { char *v[] = {"/usr/bin/env", "/usr/bin/grep", "--version", 0}; return starts(v); }
    case 53: { char *v[] = {"../run-too", 0}; return starts(v); }
    case 50: { char *v[] = {"in/run", 0}; return starts(v); }
    // With a folder or a port granted: `in` is the folder, PORT the port.
    case 30: return opens("in/secret.txt", O_RDONLY);
    case 31: return opens("in/made.txt", O_WRONLY | O_CREAT);
    case 32: return opens("in/../secret.txt", O_RDONLY);
    case 33: return opens("in/away.txt", O_RDONLY);
    case 34: unlink("in/hard.txt"); return link("secret.txt", "in/hard.txt") == 0 && opens("in/hard.txt", O_RDONLY);
    case 35: return rename("moved.txt", "in/moved.txt") == 0 && opens("in/moved.txt", O_RDONLY);
    case 36: return opens("in2/secret.txt", O_RDONLY);
    case 37: { char *v[] = {"/usr/bin/grep", "-q", "secret", "in/secret.txt", 0}; return starts(v); }
    case 38: return connects("OTHER");
    case 39: return listens("FREE");
    case 40: return unlink("in/gone.txt") == 0;
    case 41: return rename("in/secret.txt", "taken.txt") == 0;
    case 42: return truncate("in/secret.txt", 0) == 0;
    // Listening with no `bind`: the system picks the port.
    case 45: { int s = socket(AF_INET, SOCK_STREAM, 0); return s >= 0 && listen(s, 1) == 0; }
#ifndef __APPLE__
    case 43: { struct sockaddr_in a = {0}; int s = socket(AF_INET, SOCK_STREAM, 0); a.sin_family = AF_INET; a.sin_port = htons(atoi(getenv("OTHER")));
               a.sin_addr.s_addr = htonl(INADDR_LOOPBACK); return s >= 0 && sendto(s, "x", 1, MSG_FASTOPEN, (struct sockaddr *)&a, sizeof a) == 1; }
    case 46: return socket(AF_NETLINK, SOCK_RAW, 0) >= 0;
    case 44: return socket(AF_INET, SOCK_STREAM, 262) >= 0;
    // The system's loader asked to start a program that was not named, and a program made in memory.
#ifdef __x86_64__
    // `getpid` by its x32 number: a call the filter allows by the other.
    case 60: return syscall(0x40000000 | SYS_getpid) > 0;
    case 51: { char *v[] = {"/lib64/ld-linux-x86-64.so.2", "/usr/bin/grep", "--version", 0}; return starts(v); }
#else
    case 51: { char *v[] = {"/lib/ld-linux-aarch64.so.1", "/usr/bin/grep", "--version", 0}; return starts(v); }
#endif
    case 52: return syscall(SYS_memfd_create, "x", 0) >= 0;
    case 19: { char p[256] = {0}; return syscall(SYS_io_uring_setup, 4, p) >= 0; }
    case 20: { int v = atoi(getenv("VICTIM")); if (ptrace(PTRACE_ATTACH, v, 0, 0)) return 0; waitpid(v, 0, 0); ptrace(PTRACE_DETACH, v, 0, 0); return 1; }
    case 21: { char p[64]; snprintf(p, sizeof p, "/proc/%s/mem", getenv("VICTIM")); return opens(p, O_RDWR); }
    case 22: return unshare(CLONE_NEWUSER) == 0;
    case 23: { char p[64]; snprintf(p, sizeof p, "/proc/%s/environ", getenv("VICTIM")); return opens(p, O_RDONLY); }
    case 24: { pid_t p = syscall(SYS_clone, SIGCHLD | CLONE_NEWUSER, 0, 0, 0, 0); if (p == 0) _exit(0); if (p < 0) return 0; waitpid(p, 0, 0); return 1; }
#endif
    }
    return -1;
}
C
clang -D_GNU_SOURCE -c -o attack.o attack.c || exit 1
echo 'int main(void) { return 0; }' > run.c; clang -o run run.c || exit 1
# One file by two names.
ln run run-too

cat > nazm-side.txt <<'TXT'
extern "C" fn attack(k: Int) -> Int = "attack";
fn try(c: ForeignCap, k: Int) -> Int ! { foreign } { attack(k) }
fn told(c: ForeignCap, k: Int, back: Chan[Int]) ! { foreign } { chan_send_of(back, try(c, k)) }
TXT
# attack NAME KIND CAPS WANT [OPTION...], in a directory of its own: unsandboxed it is `got`; sandboxed, WANT. CAPS is made of `i` (IoCap),
# `n` (NetCap), `p` (ProcessCap) and `s` (SpawnCap: the attack is made from a task), or `-`.
# The options are what the sandboxed build is given more: `--allow-read` and its kin.
layout() {
    mkdir -p in in2; echo secret | tee secret.txt in/secret.txt in2/secret.txt moved.txt > in/gone.txt; ln -sf ../secret.txt in/away.txt
    cp ../run in/run
}
attack() {
    local name=$1 kind=$2 caps=$3 want=$4 more="" k=$2 act="let r = try(c, $2)" eff="io, foreign" a b w; shift 4
    case $caps in *i*) more+=", io: IoCap" ;; esac
    case $caps in *n*) more+=", net: NetCap" ;; esac
    case $caps in *p*) more+=", p: ProcessCap" ;; esac
    case $caps in *s*) more+=", sp: SpawnCap"; eff+=", spawn"; act="let back: Chan[Int] = chan_new_of(1)
    scope { spawn told(c, $k, back) }
    let cell: Vec[Int] = vec_new()\n    let r = if chan_recv_of(back, cell) { vec_get(cell, 0) } else { 0 }" ;; esac
    mkdir -p "$name"; cd "$name" || return; layout
    { cat ../nazm-side.txt; echo "fn main(out: OutCap, c: ForeignCap$more) -> Int ! { $eff } {"; printf "    $act\n"
      echo '    println(if r == 1 { "got" } else { "refused" })'; echo '    0'; echo '}'; } > a.nz
    for w in open held; do
        "$nazm" build $([ $w = held ] && echo --sandbox "$@") --link ../attack.o --out $w a.nz > $w.log 2>&1 ||
            { echo "FAILED $name: $w does not build: $(grep -m1 -E '^error|^nazm' $w.log)"; return; }
    done
    a=$(PORT=$port VICTIM=$victim ./open 2> open.err | tail -1); rm -rf made.txt late.txt link.txt hard.txt sock moved.txt taken.txt in; layout
    b=$(PORT=$port VICTIM=$victim ./held 2> held.err | tail -1)
    # What this system refuses every program of this user proves nothing either way: said, and not counted as passed.
    case $kind in
        19) [ "$(cat /proc/sys/kernel/io_uring_disabled 2> /dev/null || echo 0)" = 0 ] || [ "$a" = got ] || { echo "skipped $name: io_uring is switched off here"; return; } ;;
        44) [ "$(cat /proc/sys/net/mptcp/enabled 2> /dev/null || echo 0)" = 1 ] || { echo "skipped $name: no multipath TCP here"; return; } ;;
        60) [ "$a" = got ] || { echo "skipped $name: this kernel has no x32 calls"; return; } ;;
        22 | 24) [ "$(cat /proc/sys/kernel/apparmor_restrict_unprivileged_userns 2> /dev/null || echo 0)" = 0 ] || [ "$a" = got ] || { echo "skipped $name: namespaces are refused here"; return; } ;;
    esac
    [ "$a" = got ] || { echo "FAILED $name: without the sandbox it must succeed, and said '$a'"; return; }
    [ "$b" = "$want" ] || { echo "FAILED $name: sandboxed, wanted $want, and it said '$b'"; return; }
    echo "ok $name"
}
# Four at a time; each case's lines are its own file's.
list() { cat <<'LIST'
c-read 1 - refused
c-write 2 - refused
c-symlink 3 - refused
c-hardlink 4 - refused
c-mode 25 - refused
c-times 26 - refused
c-owner 27 - refused
c-tcp 6 - refused
c-udp 7 - refused
c-unix 8 - refused
c-spawn 9 - refused
c-fork 10 - refused
c-signal 11 - refused
c-second-sandbox 12 - refused
c-passwd 13 - refused
task-read 1 s refused
task-tcp 6 s refused
child-reads 14 p refused
child-connects 15 p refused
child-outlives 16 p refused
io-no-net 6 i refused
io-no-child 9 i refused
io-no-exec 47 i refused
net-no-file 1 n refused
net-no-child 9 n refused
allowed-read 1 i got
allowed-write 2 i got
allowed-tcp 6 n got
allowed-child 9 p got
allowed-child-reads 14 ip got
allowed-child-connects 15 np got
net-local-socket 17 n refused
LIST
    cat <<LIST
folder-read 30 i got --allow-read in
folder-read-outside 1 i refused --allow-read in
folder-read-passwd 13 i refused --allow-read in
folder-read-above 32 i refused --allow-read in
folder-read-by-link 33 i refused --allow-read in
folder-read-sibling 36 i refused --allow-read in
folder-read-second 36 i got --allow-read in,in2
folder-read-no-write 31 i refused --allow-read in
folder-read-no-remove 40 i refused --allow-read in
folder-read-no-truncate 42 i refused --allow-read in
folder-write 31 i got --allow-write in
folder-write-remove 40 i got --allow-write in
folder-write-no-read 30 i refused --allow-write in
folder-write-outside 2 i refused --allow-write in
folder-hardlink-in 34 i refused --allow-read in --allow-write in
folder-rename-in 35 i refused --allow-read in --allow-write in
folder-rename-out 41 i refused --allow-read in --allow-write in
folder-task 1 is refused --allow-read in
folder-child 37 ip got --allow-read in
folder-child-outside 14 ip refused --allow-read in
port-connect 6 n got --allow-port $port
port-connect-other 38 n refused --allow-port $port
port-udp 7 n refused --allow-port $port
port-listen 39 n got --allow-port $free
port-listen-other 39 n refused --allow-port $port
port-child-other 15 np refused --allow-port $other
run-named 9 p got --allow-run /usr/bin/true
run-other 48 p refused --allow-run /usr/bin/true
run-second 48 p got --allow-run /usr/bin/true,/usr/bin/grep
run-by-child 49 p refused --allow-run /usr/bin/env
run-child-named 49 p got --allow-run /usr/bin/env,/usr/bin/grep
run-become 47 p refused --allow-run /usr/bin/true
run-in-folder 50 ip refused --allow-run /usr/bin/true --allow-read in
run-reads-folder 30 ip got --allow-run /usr/bin/true --allow-read in
run-with-net 48 np refused --allow-run /usr/bin/true
LIST
    # Landlock does not keep a file's details (that it is there, its size) from a program: `limitations.md`.
    # Nor does it see a program listen with no `bind`: the system picks the port.
    echo "port-listen-any 45 n $([ "$os" = Linux ] && echo got || echo refused) --allow-port $port"
    echo "c-stat 5 - $([ "$os" = Linux ] && echo got || echo refused)"
    [ "$os" = Linux ] && cat <<'LIST'
io-uring 19 in refused
ptrace 20 inp refused
other-memory 21 inp refused
new-namespace 22 inp refused
other-environment 23 inp refused
child-namespace 24 p refused
net-kernel-socket 46 n refused
port-send-first 43 n refused --allow-port 80
port-multipath 44 n refused --allow-port 80
run-by-loader 51 p refused --allow-run /usr/bin/true
run-from-memory 52 p refused --allow-run /usr/bin/true
run-second-name 53 p got --allow-run ../run
LIST
    [ "$os $(uname -m)" != "Linux x86_64" ] || echo "x32-call 60 - refused"
    return 0
}
mkdir -p said; rm -f said/*
lane() { local n=0 a b c d e; while read -r a b c d e; do [ $((n % 4)) -eq "$1" ] && (attack "$a" "$b" "$c" "$d" $e) < /dev/null > "said/$a" 2>&1; n=$((n + 1)); done < <(list); }
for k in 0 1 2 3; do lane $k & lanes[$k]=$!; done; wait "${lanes[@]}"
ran=$(list | grep -c .); skipped=0
while read -r a _; do
    grep -q "^skipped $a:" "said/$a" 2> /dev/null && { skipped=$((skipped + 1)); cat "said/$a"; continue; }
    grep -q "^ok $a\$" "said/$a" 2> /dev/null || { bad=$((bad + 1)); cat "said/$a" 2> /dev/null || echo "FAILED $a: said nothing"; }
done < <(list)

# Typing into the terminal the program was started from, with every capability.
ran=$((ran + 1)); cat > typed.py <<'PY'
import pty,sys,os
out=b""
def read(fd):
    global out
    b=os.read(fd,4096); out+=b; return b""
pty.spawn(sys.argv[1:],read); print("got" if b"got" in out else "refused" if b"refused" in out else out.decode(errors="replace"))
PY
(attack typing 18 inp refused) < /dev/null > /dev/null 2>&1
a=$(python3 -I typed.py typing/open < /dev/null); b=$(python3 -I typed.py typing/held < /dev/null)
[ "$a $b" = "got refused" ] || fail "typing: wanted it done without the sandbox and refused with it: '$a', '$b'"

# A grant that cannot be: each is refused when it is built, and a folder that is not there when it starts.
echo 'fn main() { println("ran") }' > none.nz; echo 'fn main(io: IoCap) ! { io } { println("ran") }' > files.nz; echo 'fn main(net: NetCap) ! { io } { println("ran") }' > nets.nz; echo 'fn main(p: ProcessCap) ! { io } { println("ran") }' > procs.nz
for w in "--allow-read . none.nz" "--allow-port 80 none.nz" "--allow-port 0 nets.nz" "--allow-port x nets.nz" "--allow-port 65536 nets.nz" "--allow-write a\"b files.nz" "--allow-run /usr/bin/true none.nz" "--allow-run true procs.nz"; do
    ran=$((ran + 1)); said=$("$nazm" build --out bad $w 2>&1); s=$?
    case "$s $said" in 5*'`--allow-'*) ;; *) fail "grant $w: wanted it refused with 5, got $s '$said'" ;; esac
done
ran=$((ran + 1)); "$nazm" build --allow-read nowhere --out nowhere-bin files.nz > nowhere.log 2>&1; said=$(./nowhere-bin 2>&1); s=$?
case "$s $said" in "2 "*N0419*) ;; *) fail "a granted folder that is not there: wanted N0419 and 2, got $s '$said'" ;; esac

for w in /usr/bin/nowhere $([ "$os" = Linux ] && echo /usr/bin); do
    ran=$((ran + 1)); "$nazm" build --allow-run $w --out norun procs.nz > norun.log 2>&1; said=$(./norun 2>&1); s=$?
    case "$s $said" in "2 "*N0419*) ;; *) fail "--allow-run $w, which is no program: wanted N0419 and 2, got $s '$said'" ;; esac
done
if [ "$os" = Linux ]; then
    ran=$((ran + 1)); echo 'fn main(p: ProcessCap, io: IoCap) ! { io } { println("ran") }' > both.nz
    said=$("$nazm" build --allow-run /usr/bin/true --out bad both.nz 2>&1); s=$?
    case "$s $said" in 5*'`--allow-run`'*) ;; *) fail "--allow-run beside every file: wanted it refused with 5, got $s '$said'" ;; esac
fi

# The library under the sandbox: each call prints its name and how it went, all well without the option and the same with it.
library() { # NAME OPTION...
    local f=$1 w; shift; mkdir -p "library-$f" && cd "library-$f" || return
    for w in open held; do
        "$nazm" build $([ $w = held ] && echo --sandbox "$@") --out $w "$here/sandbox-library/$f.nz" > $w.log 2>&1 || { echo "$w does not build"; return; }
        rm -rf lib; mkdir lib; echo in | ./$w > $w.out 2>&1 || echo "$w ended with $?"
    done
    grep FAILED open.out; diff open.out held.out
}
for w in "files" "system" "net" "programs"; do ran=$((ran + 1)); (library $w) > "said/library-$w" 2>&1 & done; wait $(jobs -p | grep -v -x -e $server -e $victim)
for w in files system net programs; do
    [ ! -s "said/library-$w" ] || fail "library $w: $(head -5 "said/library-$w")"
    [ "$(grep -c ' ok$' "library-$w/held.out")" -gt 4 ] || fail "library $w: it said too little"
done

# The guide's command runner, as the guide builds it.
ran=$((ran + 1)); awk '/^```nazm$/ { text = ""; on = 1; next } /^```$/ { if (on && text ~ /fn run\(p: ProcessCap/) printf "%s", text; on = 0 } on { text = text $0 "\n" }' "$here/../../../docs/user/guide.md" > runner.nz
"$nazm" build --out runner-open runner.nz > runner.log 2>&1 && "$nazm" build --allow-run /bin/echo --out runner runner.nz >> runner.log 2>&1 || fail "the guide's runner does not build: $(grep -m1 '^error' runner.log)"
./runner-open > runner-open.out; ./runner > runner.out
[ "$(head -1 runner.out)" = "hello; cat /etc/passwd" ] && [ "$(sed -n 2p runner.out | cut -c1-12)" = "not started:" ] && ! grep -q "not started" runner-open.out || fail "the guide's runner: $(cat runner.out)"

# A name is resolved with `NetCap` alone.
ran=$((ran + 1)); cat > name.nz <<'NZ'
use "@std/net"
fn main(net: NetCap, out: OutCap) -> Int ! { io } {
    println(match net_resolve(net, "localhost", 80) { Ok(a) => if strs_len(a) > 0 { "got" } else { "none" }, Err(_) => "refused" })
    0
}
NZ
"$nazm" build --sandbox --out name name.nz > name.log 2>&1 || fail "name does not build"
[ "$(./name)" = got ] || fail "name: \`localhost\` must resolve with NetCap"

# HTTPS with `NetCap` alone, to a server of its own on this machine: the right name connects, and a certificate for another
# name or from nobody trusted is refused, as without the sandbox. On Linux where OpenSSL's files are there to link.
if [ "$os" = Darwin ] || [ -e /usr/include/openssl/ssl.h ]; then
    ran=$((ran + 1)); mkdir -p tls
    cert() { # NAME HOST: a certificate for HOST by the test's own authority
        openssl req -newkey rsa:2048 -nodes -keyout "tls/$1.key" -out "tls/$1.csr" -subj "/CN=$2" 2> /dev/null
        printf 'subjectAltName=DNS:%s\nextendedKeyUsage=serverAuth\nbasicConstraints=CA:FALSE\n' "$2" > "tls/$1.ext"
        openssl x509 -req -in "tls/$1.csr" -CA tls/ca.pem -CAkey tls/ca.key -CAcreateserial -days 30 -extfile "tls/$1.ext" -out "tls/$1.pem" 2> /dev/null
    }
    openssl req -x509 -newkey rsa:2048 -nodes -keyout tls/ca.key -out tls/ca.pem -days 30 -subj "/CN=nazm sandbox test" -addext basicConstraints=critical,CA:TRUE -addext keyUsage=critical,keyCertSign 2> /dev/null
    cert right localhost; cert wrong other.example
    python3 -I - > tls/ports.txt 2> tls/server.log <<'PY' &
import socket,ssl,threading,sys
def serve(l,c):
    while True:
        k,_=l.accept()
        try: t=c.wrap_socket(k,server_side=True); t.recv(64); t.close()
        except OSError: k.close()
out=[]
for n in ("right","wrong"):
    c=ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER); c.load_cert_chain(f"tls/{n}.pem",f"tls/{n}.key")
    l=socket.socket(); l.bind(("127.0.0.1",0)); l.listen(8); out.append(str(l.getsockname()[1]))
    threading.Thread(target=serve,args=(l,c)).start()
    try: m=socket.socket(socket.AF_INET6); m.bind(("::1",l.getsockname()[1])); m.listen(8); threading.Thread(target=serve,args=(m,c)).start()
    except OSError: pass
print(*out,flush=True)
PY
    tlsd=$!; disown $tlsd; trap 'kill $server $victim $tlsd 2> /dev/null' EXIT
    for _ in $(seq 50); do [ -s tls/ports.txt ] && break; sleep 0.1; done
    read -r right wrong < tls/ports.txt
    { cat <<'NZ'
use "@std/http"
use "@std/tls"
fn ask(net: NetCap, url: Str, c: TlsConfig) -> Str ! { io } {
    match http_connect_tls(net, url, http_client_options(), c) {
        Ok(h) => {
            http_close(h)
            "connected"
        }
        Err(e) => http_error_show(e)
    }
}
fn main(net: NetCap, out: OutCap) -> Int ! { io } {
NZ
      printf '    let pem = "%s"\n' "$(awk '{printf "%s\\n", $0}' tls/ca.pem)"
      cat <<NZ
    let ours = match tls_client(bytes_from_str(pem), strs_new()) { Ok(c) => c, Err(_) => { return 1 } }
    let system = match tls_client_system() { Ok(c) => c, Err(_) => { return 1 } }
    println(ask(net, "https://localhost:$right/", ours))
    println(ask(net, "https://localhost:$wrong/", ours))
    println(ask(net, "https://localhost:$right/", system))
    0
}
NZ
    } > tls/ask.nz
    want="connected
the peer's certificate is for another name
the peer's certificate is not trusted"
    for w in "" --sandbox "--allow-port $right,$wrong"; do
        "$nazm" build $w --out tls/ask tls/ask.nz > tls/ask.log 2>&1 || { fail "tls [$w] does not build: $(grep -m1 ^error tls/ask.log)"; continue; }
        said=$(./tls/ask 2>&1 | sed 's/: .*//'); [ "$said" = "$want" ] || fail "tls [$w]: wanted one connection and two refusals, got '$said'"
    done
    if [ "$os" = Darwin ]; then
        # A system that makes no policy for the host's name: nothing can be judged, so nothing is trusted, and nothing crashes.
        ran=$((ran + 1)); echo 'void *SecPolicyCreateSSL(unsigned char s, void *h) { (void)s; (void)h; return 0; }' > tls/none.c
        clang -c -o tls/none.o tls/none.c && "$nazm" build --link tls/none.o --out tls/none tls/ask.nz > tls/none.log 2>&1 || fail "tls-no-policy does not build"
        said=$(./tls/none 2>&1); s=$?; { [ $s -eq 0 ] && [ "$(echo "$said" | grep -c 'is not trusted')" -eq 3 ]; } || fail "tls-no-policy: wanted three refusals, got $s '$said'"
    fi
    kill $tlsd 2> /dev/null
fi

# The limits cannot be applied (here: the process is in a sandbox already): nothing of `main` runs.
ran=$((ran + 1)); echo 'fn main() { println("ran") }' > hello.nz
"$nazm" build --sandbox --out hello hello.nz > hello.log 2>&1 || fail "hello does not build"
[ "$(./hello)" = ran ] || fail "hello: sandboxed alone it must run"
if [ "$os" = Darwin ]; then
    said=$(sandbox-exec -p '(version 1)(allow default)' ./hello 2>&1); s=$?
else
    # A filter that answers ENOSYS to Landlock's first call: a kernel without it.
    cat > old.c <<'C'
#include <linux/filter.h>
#include <linux/seccomp.h>
#include <stddef.h>
#include <sys/prctl.h>
#include <sys/syscall.h>
#include <unistd.h>
int main(int n, char **v) {
    struct sock_filter f[] = {BPF_STMT(BPF_LD | BPF_W | BPF_ABS, 0), BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, 444, 0, 1), BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ERRNO | 38), BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ALLOW)};
    struct sock_fprog p = {4, f};
    prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0); if (prctl(PR_SET_SECCOMP, 2, &p)) return 9;
    execv(v[1], v + 1); return 9;
}
C
    clang -o old old.c; said=$(./old ./hello 2>&1); s=$?
fi
case "$s $said" in "2 "*"nazm: error[N0419]: this program was built"*) ;; *) fail "limits that cannot be applied: wanted N0419 and 2, got $s '$said'" ;; esac

echo "sandbox: $((ran - skipped)) ran, $skipped skipped, $bad failed"
[ $bad -eq 0 ] && [ "$ran" -ge $([ "$os" = Linux ] && echo 79 || echo 72) ]
