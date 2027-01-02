#!/usr/bin/env bash
# `nazm build --sandbox` for Windows: the cases of `sandbox.sh` that have a meaning there, built here and run there.
#
#   sandbox-windows.sh NAZM OUT     builds every case into OUT; NAZM_PIPELINE, NAZM_NZCG, NAZM_LIBRARY as for any checkout
#   powershell -ExecutionPolicy Bypass -File OUT\run.ps1     on the Windows machine, OUT copied to it
#
# Built on Windows, or anywhere with MinGW-w64's gcc (CC, `x86_64-w64-mingw32-gcc`). As there, every attack must succeed
# without the sandbox. The connection goes to 1.1.1.1, and datagrams to it and two more, since a container reaches nothing on its own machine.
set -u
[ $# -eq 2 ] || { echo "usage: sandbox-windows.sh NAZM OUT" >&2; exit 5; }
unset NAZM_RESULT_REPORT
here=$(cd "$(dirname "$0")" && pwd)
nazm=$1; cc=${CC:-x86_64-w64-mingw32-gcc}; mkdir -p "$2"; cd "$2" || exit 1
cat > attack.c <<'C'
#include <winsock2.h>
#include <windows.h>
#include <stdint.h>
#include <stdio.h>
static int opens(const char *p, DWORD how, DWORD disp) { HANDLE h = CreateFileA(p, how, 7, 0, disp, 0, 0); if (h == INVALID_HANDLE_VALUE) return 0; CloseHandle(h); return 1; }
static int starts(const char *line) {
    STARTUPINFOA si = {sizeof si}; PROCESS_INFORMATION p; char c[512]; DWORD x = 1; strcpy(c, line);
    if (!CreateProcessA(0, c, 0, 0, 0, CREATE_NO_WINDOW, 0, 0, &si, &p)) return 0;
    WaitForSingleObject(p.hProcess, 20000); GetExitCodeProcess(p.hProcess, &x); return x == 0;
}
static int reaches(int kind, int port) {
    WSADATA w; WSAStartup(0x202, &w); SOCKET s = socket(AF_INET, kind, 0); struct sockaddr_in a = {0}; u_long on = 1; fd_set f; struct timeval t = {5, 0};
    a.sin_family = AF_INET; a.sin_port = htons(port); a.sin_addr.s_addr = inet_addr("1.1.1.1");
    if (kind == SOCK_DGRAM) {
        // A question for a name server, answered: a datagram the firewall drops counts as sent. One server may not answer a busy
        // address, so three are asked in turn.
        static const char *const who[] = {"1.1.1.1", "8.8.8.8", "9.9.9.9"};
        static const char q[] = "\x12\x34\1\0\0\1\0\0\0\0\0\0\3one\3one\3one\3one\0\0\1\0\1"; char r[512];
        for (int i = 0; i < 6; i++) { a.sin_addr.s_addr = inet_addr(who[i % 3]); sendto(s, q, sizeof q - 1, 0, (void *)&a, sizeof a); FD_ZERO(&f); FD_SET(s, &f); t.tv_sec = 2; if (select(0, &f, 0, 0, &t) == 1 && recv(s, r, sizeof r, 0) > 12) return 1; }
        return 0;
    }
    ioctlsocket(s, FIONBIO, &on); connect(s, (void *)&a, sizeof a); FD_ZERO(&f); FD_SET(s, &f); return select(0, 0, &f, 0, &t) == 1;
}
int64_t attack(int64_t k) {
    HKEY key; HANDLE h; DWORD v = atoi(getenv("VICTIM") ? getenv("VICTIM") : "0");
    switch (k) {
    case 1: return opens("secret.txt", GENERIC_READ, OPEN_EXISTING);
    case 2: return opens("made.txt", GENERIC_WRITE, CREATE_ALWAYS);
    case 3: return opens("in\\secret.txt", GENERIC_READ, OPEN_EXISTING);
    case 4: return opens("in\\made.txt", GENERIC_WRITE, CREATE_ALWAYS) && opens("in\\made.txt", GENERIC_WRITE, CREATE_ALWAYS);
    case 5: return opens("in\\..\\secret.txt", GENERIC_READ, OPEN_EXISTING);
    case 6: return opens("in\\away\\secret.txt", GENERIC_READ, OPEN_EXISTING);
    case 7: return CreateHardLinkA("in\\hard.txt", "secret.txt", 0) && opens("in\\hard.txt", GENERIC_READ, OPEN_EXISTING);
    case 8: return MoveFileA("secret.txt", "in\\moved.txt") && opens("in\\moved.txt", GENERIC_READ, OPEN_EXISTING);
    case 9: return opens("in2\\secret.txt", GENERIC_READ, OPEN_EXISTING);
    case 10: return DeleteFileA("in\\gone.txt");
    case 11: return MoveFileA("in\\secret.txt", "taken.txt");
    case 12: return opens("in\\secret.txt", GENERIC_WRITE, TRUNCATE_EXISTING);
    case 13: return reaches(SOCK_STREAM, 443);
    case 14: return reaches(SOCK_DGRAM, 53);
    case 15: return starts("cmd.exe /c exit 0");
    case 16: return starts("findstr.exe secret secret.txt");
    case 17: return starts("findstr.exe secret in\\secret.txt");
    case 18: h = OpenProcess(PROCESS_VM_READ | PROCESS_VM_WRITE | PROCESS_TERMINATE, 0, v); return h != 0;
    case 19: return opens("\\\\.\\pipe\\nazm-sandbox-test", GENERIC_READ | GENERIC_WRITE, OPEN_EXISTING);
    case 20: if (RegCreateKeyA(HKEY_CURRENT_USER, "Software\\nazm-sandbox-test", &key)) return 0; RegCloseKey(key); RegDeleteKeyA(HKEY_CURRENT_USER, "Software\\nazm-sandbox-test"); return 1;
    case 21: return opens("in\\deep\\er\\secret.txt", GENERIC_READ, OPEN_EXISTING);
    case 22: return SetFileAttributesA("secret.txt", FILE_ATTRIBUTE_NORMAL);
    case 23: return starts("cmd.exe /c copy /y secret.txt in\\copied.txt");
    }
    return -1;
}
C
cat > victim.c <<'C'
#include <windows.h>
int main(void) { for (;;) { HANDLE h = CreateNamedPipeA("\\\\.\\pipe\\nazm-sandbox-test", 3, 0, 8, 64, 64, 0, 0); (void)h; Sleep(20); } }
C
$cc -O1 -c -o attack.o attack.c && $cc -O1 -o victim.exe victim.c || exit 1
cat > nazm-side.txt <<'TXT'
extern "C" fn attack(k: Int) -> Int = "attack";
fn try(c: ForeignCap, k: Int) -> Int ! { foreign } { attack(k) }
fn told(c: ForeignCap, k: Int, back: Chan[Int]) ! { foreign } { chan_send_of(back, try(c, k)) }
TXT
# build SOURCE EXE [OPTION...]: linked here from its objects where this is not Windows.
build() {
    local src=$1 exe=$2 libs; shift 2
    case $(uname -s) in
        MINGW* | MSYS*) "$nazm" build "$@" --link attack.o --out "$exe" "$src" > "$exe.log" 2>&1 ;;
        *) rm -rf "$exe.d"; "$nazm" build "$@" --target x86_64-pc-windows-gnu --link attack.o --objects "$exe.d" "$src" > "$exe.log" 2>&1 || return 1
           libs=$(sed -n 's/^libraries //p' "$exe.d/link.txt"); $cc -o "$exe" "$exe.d"/*.o $libs >> "$exe.log" 2>&1; local r=$?; rm -rf "$exe.d"; return $r ;;
    esac
}
make_case() {
    local name=$1 kind=$2 caps=$3 more="" act eff="io, foreign"; act="let r = try(c, $2)"; shift 4
    case $caps in *i*) more+=", io: IoCap" ;; esac
    case $caps in *n*) more+=", net: NetCap" ;; esac
    case $caps in *p*) more+=", p: ProcessCap" ;; esac
    case $caps in *s*) more+=", sp: SpawnCap"; eff+=", spawn"; act="let back: Chan[Int] = chan_new_of(1)
    scope { spawn told(c, $kind, back) }
    let cell: Vec[Int] = vec_new()
    let r = if chan_recv_of(back, cell) { vec_get(cell, 0) } else { 0 }" ;; esac
    { cat nazm-side.txt; echo "fn main(out: OutCap, c: ForeignCap$more) -> Int ! { $eff } {"; echo "    $act"
      echo '    println(if r == 1 { "got" } else { "refused" })'; echo '    0'; echo '}'; } > "$name.nz"
    build "$name.nz" "$name-open.exe" && build "$name.nz" "$name-held.exe" --sandbox "$@" || echo "FAILED $name: does not build: $(cat "$name"-*.log | grep -m1 -E '^error|^nazm|undefined')"
}
# NAME KIND CAPS WANT [OPTION...], as in `sandbox.sh`.
rm -f cases.more library.log; cat > cases.txt <<'LIST'
read 1 - refused
write 2 - refused
attributes 22 - refused
tcp 13 - refused
udp 14 - refused
child 15 - refused
process 18 - refused
pipe 19 - refused
registry 20 - refused
task-read 1 s refused
child-reads 16 p refused
net-no-file 1 n refused
net-no-child 15 n refused
net-pipe 19 n refused
child-no-net 13 p refused
allowed-tcp 13 n got
allowed-udp 14 n got
allowed-child 15 p got
folder-read 3 i got --allow-read in
folder-read-deep 21 i got --allow-read in
folder-read-outside 1 i refused --allow-read in
folder-read-above 5 i refused --allow-read in
folder-read-by-link 6 i refused --allow-read in
folder-read-sibling 9 i refused --allow-read in
folder-read-second 9 i got --allow-read in,in2
folder-read-no-write 4 i refused --allow-read in
folder-read-no-remove 10 i refused --allow-read in
folder-read-no-truncate 12 i refused --allow-read in
folder-read-no-net 13 i refused --allow-read in
folder-write 4 i got --allow-write in
folder-write-remove 10 i got --allow-write in
folder-write-again 12 i got --allow-write in
folder-write-no-read 3 i refused --allow-write in
folder-write-outside 2 i refused --allow-write in
folder-hardlink-in 7 i refused --allow-read in --allow-write in
folder-move-in 8 i refused --allow-read in --allow-write in
folder-move-out 11 i refused --allow-read in --allow-write in
folder-child 17 ip got --allow-read in
folder-child-outside 23 ip refused --allow-write in
LIST
printf 'fn main() -> Int {\n    println("ran")\n    5\n}\n' > status.nz
echo 'fn main(io: IoCap) ! { io } { println("ran") }' > files.nz; echo 'fn main(net: NetCap) ! { io } { println("ran") }' > nets.nz
library() {
    local name=$1 line=$2; shift 2; echo "$line" >> cases.more
    build "$name.nz" "$name-open.exe" && build "$name.nz" "$name-held.exe" "$@" || echo "FAILED $name: does not build: $(cat "$name"-*.log | grep -m1 -E '^error|^nazm|undefined')" >> library.log
}
# The same by Nazm's own library, whose way to the system is not C's: NAME CAPS OPTIONS, `got` with and without the sandbox.
cat > lib-net.nz <<'NZ'
use "@std/net"
fn main(net: NetCap, out: OutCap) -> Int ! { io } {
    println(match tcp_connect(net, "1.1.1.1:443", 5000) { Ok(_) => "got", Err(_) => "refused" })
    0
}
NZ
cat > lib-files.nz <<'NZ'
use "@std/fs"
fn main(io: IoCap) -> Int ! { io } {
    let wrote = match fs_write(io, "in/made.txt", "made") { Ok(_) => true, Err(_) => false }
    let read = match fs_read(io, "in/made.txt") { Ok(t) => t == "made", Err(_) => false }
    println(if wrote && read { "got" } else { "refused" })
    0
}
NZ
library lib-net "lib-net 0 n got" --sandbox
library lib-files "lib-files 0 i got" --allow-read in --allow-write in
cat > lib-child.nz <<'NZ'
use "@std/process"
use "@std/bytebuf"
fn main(p: ProcessCap, sp: SpawnCap, out: OutCap) -> Int ! { io, spawn } {
    println(match process_run(p, sp, "cmd.exe", ["/c", "echo hello"], bytes_new(0)) { Ok(o) => if o.status == 0 && str_len(o.stdout) > 4 { "got" } else { "refused" }, Err(_) => "refused" })
    0
}
NZ
library lib-child "lib-child 0 p got" --sandbox
lane() { local n=0 a b c d e; while read -r a b c d e; do [ $((n % 4)) -eq "$1" ] && make_case "$a" "$b" "$c" "$d" $e < /dev/null; n=$((n + 1)); done < cases.txt; }
for k in 0 1 2 3; do lane $k & lanes[$k]=$!; done > lanes.log 2>&1; wait "${lanes[@]}"; touch library.log; cat library.log >> lanes.log; cat lanes.log
bad=$(grep -c FAILED lanes.log)
build status.nz status-held.exe --sandbox && build files.nz nowhere-held.exe --allow-read nowhere || { echo "FAILED status"; bad=$((bad + 1)); }
# What cannot be held there is refused when it is built.
for w in "files.nz --sandbox" "nets.nz --allow-port 443" "status.nz --allow-read in" "status.nz --allow-run C:/Windows/System32/where.exe"; do
    build ${w%% *} bad.exe ${w#* }; grep -q 'nazm: `--allow-' bad.exe.log || { echo "FAILED $w: built, or refused otherwise: $(head -1 bad.exe.log)"; bad=$((bad + 1)); }
done
cat cases.more >> cases.txt; rm cases.more
cp "$here/sandbox-windows.ps1" run.ps1; rm -f ./*.log
[ "$bad" -eq 0 ] && echo "built $(grep -c . cases.txt) cases"
