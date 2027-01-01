#!/usr/bin/env bash
# A program built here for another system (`openspec/changes/cross-build`), in two halves, since it runs elsewhere:
#
#   cross-build.sh build NAZM KITS OUT TARGET...   builds every program for each TARGET, and the refusals; OUT is made.
#                                                  The first TARGET is of another system, which only a kit links
#   cross-build.sh run OUT TARGET                  on TARGET's own system: runs them, and compares with what is expected
#
# `build` needs NAZM_PIPELINE, NAZM_NZCG and NAZM_LIBRARY as for any checkout, and `lld` on PATH or NAZM_LLD. What is
# expected is what the same program, built for this system by the same `nazm`, wrote and ended with here.
set -u
usage() { sed -n '4,6s/^# *//p' "$0" >&2; exit 5; }
mode=${1:-}; bad=0; ran=0
failed() { bad=$((bad + 1)); echo "FAILED $*"; }
# One program: its output, then its status. `CROSS_SELF` is for `tests/cross/children.nz`, which starts itself.
ended() { ( cd "$1" && export CROSS_SELF="$2" && { "$2" < /dev/null 2> /dev/null; echo "status $?"; } | tr -d '\r' ); }

case $mode in
run)
    [ $# -eq 3 ] || usage
    here=$(cd "$2" && pwd)/$3; work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
    for p in "$here"/*.prog*; do
        [ -f "$p" ] || continue
        name=$(basename "$p"); name=${name%%.prog*}; ran=$((ran + 1))
        chmod +x "$p" 2> /dev/null; mkdir "$work/$name"
        got=$(ended "$work/$name" "$p")
        [ "$got" = "$(tr -d '\r' < "$2/expected/$name")" ] || failed "$3 $name: wrote '$(printf '%s' "$got" | tail -c 300 | tr '\n' '|')'"
    done
    [ "$ran" -eq "$(ls "$2/expected" | wc -l)" ] || failed "$3: $ran programs, where $(ls "$2/expected" | wc -l | tr -d ' ') are expected"
    ;;
build)
    [ $# -ge 5 ] || usage
    nazm=$2; export NAZM_KITS=$3; out=$4; shift 4
    [ ! -e "$out" ] || { echo "$out is there already" >&2; exit 5; }
    root=$(cd "$(dirname "$0")/../../.." && pwd); mkdir -p "$out/expected"; out=$(cd "$out" && pwd)
    export NAZM_USER_CACHE_DIR="$out.user" NAZM_CACHE_DIR="$out.store"
    exe() { case $1 in *windows*) echo .exe ;; esac; }
    one() {
        name=$(basename "$1" .nz); work="$out.work/$name"; mkdir -p "$work"
        "$nazm" build "$1" --out "$work/here" > "$work/said" 2>&1 || { rm -rf "$work"; return; } # not a program
        ended "$work" "$work/here" > "$out/expected/$name"
        for t in "${@:2}"; do
            "$nazm" build --target "$t" "$1" --out "$out/$t/$name.prog$(exe "$t")" > "$work/said" 2>&1 || { echo "FAILED $t $name: $(tail -n 4 "$work/said" | tr '\n' '|')" | tee -a "$out.failed"; }
        done
    }
    for t in "$@"; do mkdir "$out/$t"; done
    n=0
    for f in "$root"/tests/compat/v1/run/*.nz "$root"/tests/compat/v1/trap/*.nz "$root"/toolchain/codegen/tests/programs/*.nz "$root"/tests/cross/*.nz; do
        one "$f" "$@" & n=$((n + 1)); [ $((n % 4)) -ne 0 ] || wait
    done
    wait
    for f in "$root"/tests/cross/*.nz; do
        name=$(basename "$f" .nz); [ "$(tail -n 1 "$out/expected/$name" 2> /dev/null)" = "status 0" ] || failed "$name does not build and run here"
    done
    ran=$(ls "$out/expected" | wc -l); [ "$ran" -ge 50 ] || failed "only $ran programs were built here"
    [ ! -s "$out.failed" ] || bad=$((bad + $(wc -l < "$out.failed")))

    # What is refused, and that nothing is left where the program would be.
    t=$1; printf 'fn main() { println("hi") }\n' > "$out.work/hi.nz"
    check() { # NAME STATUS PATTERN COMMAND...
        local name=$1 status=$2 want=$3 said got; shift 3; ran=$((ran + 1)); rm -f "$out.work/hi"
        said=$("$@" 2>&1); got=$?
        [ "$got" -eq "$status" ] && printf '%s' "$said" | grep -q -- "$want" || failed "$name: wanted $status and '$want', got $got and '${said:0:400}'"
        [ "$status" -eq 0 ] || [ ! -e "$out.work/hi" ] || failed "$name: a program was left"
    }
    b=("$nazm" build --target "$t" "$out.work/hi.nz" --out "$out.work/hi")
    check "as given" 0 '' "${b[@]}"
    check "the provenance record" 0 '"cross_link": {.*"kit": {.*"linker": ".*LLD ' sh -c '"$@" --provenance "$0" > /dev/null 2>&1 && tr "\n" " " < "$0"' "$out.work/hi.json" "${b[@]}"
    check "doctor, the kits" 0 "links .*$t.* with .*LLD" "$nazm" doctor
    check "doctor, a changed kit" 0 "cannot be linked: $t: .* is not the file .kit.txt. lists" sh -c 'mkdir "$0/changed" && cp -R "$NAZM_KITS/$1" "$0/changed/$1" && for f in "$0/changed/$1"/lib*; do echo x >> "$f"; done && NAZM_KITS="$0/changed" exec "$2" doctor' "$out.work" "$t" "$nazm"
    check "no kits here" 4 "this host has no linker for .$t.; build it with .--objects DIR." env NAZM_KITS="$out.work/none" NAZM_LLD="$out.work/hi.nz" "${b[@]}"
    check "a kit that lacks a file" 4 "its kit is not whole: " sh -c 'mkdir -p "$0/half/$1" && NAZM_KITS="$0/half" exec "$2" build --target "$1" "$0/hi.nz" --out "$0/hi"' "$out.work" "$t" "$nazm"
    check "kits by a relative path" 4 'NAZM_KITS. names .kits., which is not an absolute path' env NAZM_KITS=kits "${b[@]}"
    check "a linker by a relative path" 4 'NAZM_LLD. names .lld., which is not an absolute path' env NAZM_LLD=lld "${b[@]}"
    check "a linker that is not there" 4 'NAZM_LLD. names .*, which is not a file' env NAZM_LLD="$out.work/nowhere" "${b[@]}"
    false=$(type -P false); [ ! -f "$false.exe" ] || false=${false%.exe}.exe
    check "a linker that fails" 4 "the linker failed (.*false.*, for .$t.)" env NAZM_LLD="$false" "${b[@]}"
    check "--debug" 5 '.--debug. is for a program of this system' "${b[@]}" --debug
    check "--release" 5 'another target is not hardened yet' "${b[@]}" --release
    # Between the two Linux architectures, `--release` and `--debug` are the distribution's tools' work, not a kit's, which
    # would leave out the hardening and the debug information.
    other=$(uname -s -m); case $other in "Linux x86_64") other=aarch64 ;; "Linux aarch64") other=x86_64 ;; *) other= ;; esac
    case " $* " in *" ${other:-none}-unknown-linux-gnu "*)
        for how in --release --debug; do
            ran=$((ran + 1))
            said=$(NAZM_LLD="$false" "$nazm" build --target "$other-unknown-linux-gnu" "$how" "$out.work/hi.nz" --out "$out.work/hi" 2>&1)
            case $said in *"the linker failed"*) failed "$how for the other Linux was linked by a kit" ;; esac
        done ;;
    esac
    rm -rf "$out.work" "$out.user" "$out.store" "$out.failed"
    ;;
*) usage ;;
esac
echo "cross-build $mode: $ran ran, $bad failed"
[ "$bad" -eq 0 ]
