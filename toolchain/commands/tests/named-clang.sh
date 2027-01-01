#!/usr/bin/env bash
# `NAZM_CLANG` (`openspec/changes/windows-linker`, D1): the `clang` it names is the one every command starts, one that
# cannot be used is an error and not a reason to use another, and what the build leaves names it.
#
#   named-clang.sh NAZM OUT     NAZM_PIPELINE, NAZM_NZCG and NAZM_LIBRARY as for any checkout; OUT is made
#
# The Windows archive's own clang, found without the variable, is `bundled-windows.ps1`'s.
set -u
[ $# -eq 2 ] || { echo "usage: named-clang.sh NAZM OUT" >&2; exit 5; }
unset NAZM_RESULT_REPORT NAZM_CLANG
nazm=$1; mkdir -p "$2/a folder" && cd "$2" || exit 1
here=$PWD; real=$(command -v clang) || { echo "no clang on PATH" >&2; exit 1; }
export NAZM_USER_CACHE_DIR="$here/user" NAZM_CACHE_DIR="$here/store"
printf 'fn main() { println("hi") }\n' > hello.nz
# Three drivers: one that keeps what it was asked and does clang's work, its twin elsewhere, and one that is broken.
named="$here/a folder/clang"; twin="$here/twin-clang"; broken="$here/broken/clang"; mkdir broken
printf '#!/bin/sh\necho "$*" >> "%s/started"\nexec "%s" "$@"\n' "$here" "$real" > "$named"; cp "$named" "$twin"
printf '#!/bin/sh\necho "no compiler here" >&2\nexit 1\n' > "$broken"; chmod +x "$named" "$twin" "$broken"
printf 'not a program\n' > plain
bad=0; ran=0
# NAME STATUS PATTERN COMMAND...: its status, and both its outputs as one line, which PATTERN is found in.
check() {
    local name=$1 status=$2 want=$3 said got; shift 3; ran=$((ran + 1))
    said=$("$@" 2>&1); got=$?; said=$(printf '%s' "$said" | tr '\n' '|')
    [ "$got" -eq "$status" ] && printf '%s' "$said" | grep -q -- "$want" || { bad=$((bad + 1)); echo "FAILED $name: wanted $status and '$want', got $got and '${said:0:600}'"; }
}
build() { rm -f hello; "$nazm" build "$@" hello.nz --out hello && ./hello; }
with() { local clang=$1; shift; ( export NAZM_CLANG="$clang"; "$@" ); }
fresh='"compiled":[1-9][0-9]*,"reused":0'; kept='"compiled":0,"reused":[1-9]'

check "PATH's, first" 0 "$fresh" build --build-report
check "PATH's, again" 0 "$kept" build --build-report
# Each driver's objects are its own, though these three are one compiler.
check "another driver reuses none of its objects" 0 "$fresh" with "$named" build --build-report
[ -s started ] || { bad=$((bad + 1)); echo "FAILED: the named clang was not started"; }
check "the same one reuses its own" 0 "$kept" with "$named" build --build-report
check "a third reuses neither's" 0 "$fresh" with "$twin" build --build-report
check "PATH's reuses its own" 0 "$kept" build --build-report
# The compile and the link both.
rm -f started; check "without the cache" 0 '|hi$' with "$named" build --no-cache
ran=$((ran + 1)); grep -v '[-]###' started | grep -q -- ' -c ' && grep -v '[-]###' started | grep -qv -- ' -c ' || { bad=$((bad + 1)); echo "FAILED: the named clang did not compile and link"; }
rm -f started; check "--backend nazm links with it" 0 'hi$' with "$named" build --backend nazm
ran=$((ran + 1)); grep -qsv -- ' -c ' started || { bad=$((bad + 1)); echo "FAILED: --backend nazm did not start the named clang"; }
check "the provenance names it" 0 "\"driver\": \"$named\"" with "$named" sh -c "'$nazm' build --provenance p.json hello.nz --out hello && cat p.json"
check "and PATH's as before" 0 '"driver": "clang"' sh -c "'$nazm' build --provenance p.json hello.nz --out hello && cat p.json"
check "doctor names it" 0 "named by .NAZM_CLANG.: $named" with "$named" "$nazm" doctor
check "the runtime is built by it" 0 'built the hosted runtime' with "$named" "$nazm" runtime build --out rt

# PATH has a good one throughout: none of these may use it.
for what in "$here/nowhere/clang|is not a file" "$here/a folder|is not a file" "clang|is not an absolute path" "broken/clang|is not an absolute path"; do
    rm -f hello; check "${what%%|*}" 4 "NAZM_CLANG. names .${what%%|*}., which ${what##*|}" with "${what%%|*}" build
    ran=$((ran + 1)); [ ! -e hello ] || { bad=$((bad + 1)); echo "FAILED ${what%%|*}: a program was built"; }
done
check "doctor, a wrong path" 4 'MISSING .*NAZM_CLANG. names .*Set .NAZM_CLANG.' with "$here/nowhere" "$nazm" doctor
check "the runtime, a wrong path" 4 'NAZM_CLANG. names' with "$here/nowhere" "$nazm" runtime build --out rt2
check "a broken one" 4 'no compiler here' with "$broken" build --no-cache
check "no program" 4 "clang. (.$here/plain.) could not be started" with "$here/plain" build --no-cache
echo "named-clang: $ran ran, $bad failed"
[ "$bad" -eq 0 ]
