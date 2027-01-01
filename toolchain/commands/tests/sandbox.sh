#!/usr/bin/env bash
# `nazm build --sandbox` (openspec enforced-capabilities): what a sandboxed program cannot do. macOS.
#
#   sandbox.sh NAZM OUT     NAZM_PIPELINE, NAZM_NZCG and NAZM_LIBRARY as for any checkout build
#
# Every attack is built twice, and must SUCCEED without `--sandbox` and be refused with it: a refusal alone would prove
# nothing. An attack prints `got` for what it reached and `refused` otherwise. Nothing outside OUT is written.
set -u
[ $# -eq 2 ] || { echo "usage: sandbox.sh NAZM OUT" >&2; exit 5; }
[ "$(uname -s)" = Darwin ] || { echo "skipped: macOS only so far"; exit 0; }
nazm=$1; mkdir -p "$2"; out=$(cd "$2" && pwd -P); cd "$out" || exit 1
ran=0; bad=0
fail() { bad=$((bad + 1)); echo "FAILED $*"; }

echo secret > secret.txt
# A listener on a free local port, for the connections.
/usr/bin/python3 -I - > port.txt <<'PY' &
import socket,sys,threading
s=socket.socket(); s.bind(("127.0.0.1",0)); s.listen(64); print(s.getsockname()[1],flush=True)
while True: s.accept()[0].close()
PY
server=$!; sleep 300 & victim=$!
trap 'kill $server $victim 2> /dev/null' EXIT
for _ in $(seq 50); do [ -s port.txt ] && break; sleep 0.1; done
port=$(cat port.txt); [ -n "$port" ] || { echo "no listener"; exit 1; }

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
extern char **environ;
int sandbox_init(const char *, uint64_t, char **);
static int opens(const char *p, int how) { int f = open(p, how, 0600); if (f < 0) return 0; close(f); return 1; }
static int connects(void) {
    struct sockaddr_in a = {0}; int s = socket(AF_INET, SOCK_STREAM, 0); if (s < 0) return 0;
    a.sin_family = AF_INET; a.sin_port = htons(atoi(getenv("PORT"))); a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    int r = connect(s, (struct sockaddr *)&a, sizeof a) == 0; close(s); return r;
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
    case 6: return connects();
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
    case 15: { char p[16]; strcpy(p, getenv("PORT")); char *v[] = {"/usr/bin/nc", "-z", "127.0.0.1", p, 0}; return starts(v); }
    case 16: { char *v[] = {"/bin/sh", "-c", "(sleep 0.3; echo late > late.txt) & exit 0", 0}; unlink("late.txt"); starts(v); usleep(800000); return stat("late.txt", &st) == 0 && st.st_size > 0; }
    }
    return -1;
}
C
clang -c -o attack.o attack.c || exit 1

cat > nazm-side.txt <<'TXT'
extern "C" fn attack(k: Int) -> Int = "attack";
fn try(c: ForeignCap, k: Int) -> Int ! { foreign } { attack(k) }
fn told(c: ForeignCap, k: Int, back: Chan[Int]) ! { foreign } { chan_send_of(back, try(c, k)) }
TXT
# attack NAME KIND CAPS WANT, in a directory of its own: unsandboxed it is `got`; sandboxed, WANT. CAPS is made of `i` (IoCap),
# `n` (NetCap), `p` (ProcessCap) and `s` (SpawnCap: the attack is made from a task), or `-`.
attack() {
    local name=$1 kind=$2 caps=$3 want=$4 more="" act="let r = try(c, $2)" eff="io, foreign" a b w
    case $caps in *i*) more+=", io: IoCap" ;; esac
    case $caps in *n*) more+=", net: NetCap" ;; esac
    case $caps in *p*) more+=", p: ProcessCap" ;; esac
    case $caps in *s*) more+=", sp: SpawnCap"; eff+=", spawn"; act="let back: Chan[Int] = chan_new_of(1)
    scope { spawn told(c, $2, back) }
    let cell: Vec[Int] = vec_new()\n    let r = if chan_recv_of(back, cell) { vec_get(cell, 0) } else { 0 }" ;; esac
    mkdir -p "$name"; cd "$name" || return; echo secret > secret.txt
    { cat ../nazm-side.txt; echo "fn main(out: OutCap, c: ForeignCap$more) -> Int ! { $eff } {"; printf "    $act\n"
      echo '    println(if r == 1 { "got" } else { "refused" })'; echo '    0'; echo '}'; } > a.nz
    for w in open held; do
        "$nazm" build $([ $w = held ] && echo --sandbox) --link ../attack.o --out $w a.nz > $w.log 2>&1 ||
            { echo "FAILED $name: $w does not build: $(grep -m1 -E '^error|^nazm' $w.log)"; return; }
    done
    a=$(PORT=$port VICTIM=$victim ./open 2> open.err | tail -1); rm -f made.txt
    b=$(PORT=$port VICTIM=$victim ./held 2> held.err | tail -1)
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
c-stat 5 - refused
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
net-no-file 1 n refused
net-no-child 9 n refused
allowed-read 1 i got
allowed-write 2 i got
allowed-tcp 6 n got
allowed-child 9 p got
allowed-child-reads 14 ip got
allowed-child-connects 15 np got
LIST
}
mkdir -p said; rm -f said/*
lane() { local n=0 a b c d; while read -r a b c d; do [ $((n % 4)) -eq "$1" ] && (attack "$a" "$b" "$c" "$d") < /dev/null > "said/$a" 2>&1; n=$((n + 1)); done < <(list); }
for k in 0 1 2 3; do lane $k & lanes[$k]=$!; done; wait "${lanes[@]}"
ran=$(list | grep -c .)
while read -r a _; do grep -q "^ok $a\$" "said/$a" 2> /dev/null || { bad=$((bad + 1)); cat "said/$a" 2> /dev/null || echo "FAILED $a: said nothing"; }; done < <(list)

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

# The limits cannot be applied (here: the process is in a sandbox already): nothing of `main` runs.
ran=$((ran + 1)); echo 'fn main() { println("ran") }' > hello.nz
"$nazm" build --sandbox --out hello hello.nz > hello.log 2>&1 || fail "hello does not build"
[ "$(./hello)" = ran ] || fail "hello: sandboxed alone it must run"
said=$(sandbox-exec -p '(version 1)(allow default)' ./hello 2>&1); s=$?
case "$s $said" in "2 "*"nazm: error[N0419]: this program was built"*) ;; *) fail "hello inside another sandbox: wanted N0419 and 2, got $s '$said'" ;; esac

echo "sandbox: $ran ran, $bad failed"
[ $bad -eq 0 ] && [ "$ran" -ge 30 ]
