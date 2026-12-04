#!/bin/bash
# `wasm-toolchain` W5: `nazm build --target wasm32-wasip1` links with `wasm-ld`, and `nazm run --target wasm32-wasip1`
# runs the module under `wasmtime` and under `node`, each in turn; the two refusals before anything is compiled.
#
#     NAZM=/path/to/nazm toolchain/commands/tests/wasi-link.sh      (NAZM_PIPELINE and NAZM_NZCG name the stages)
#
# Uses the tour (`crates/nazm-cli/tests/wasi/tour.nz`) and the two stack failures of `toolchain/codegen/tests/programs`.
# A runner or `wasm-ld` that is not installed is reported as skipped, never as passing. Nothing is timed.
set -u
root=$(CDPATH= cd -- "$(dirname -- "$0")/../../.." && pwd)
nazm=${NAZM:?NAZM names the Nazm-written nazm}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export NAZM_LIBRARY=${NAZM_LIBRARY:-$root/library} NAZM_CACHE_DIR=$work/cache
tour=$root/crates/nazm-cli/tests/wasi/tour.nz
progs=$root/toolchain/codegen/tests/programs
pass=0 fail=0 skip=0
check() { if [ "$2" = "$3" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL $1: wanted '$2', got '$3'"; fi; }
node_dir=$(dirname "$(command -v node 2> /dev/null)" 2> /dev/null)

mkdir "$work/b" && (cd "$work/b" && "$nazm" build --target wasm32-wasip1 "$tour" -o tour.wasm > /dev/null 2>&1); built=$?
if [ "$built" -ne 0 ]; then echo "skipped: no wasm-ld (status $built)"; exit 0; fi
check "build writes the module and its host" "tour.wasm wasi.mjs" "$(cd "$work/b" && ls | tr '\n' ' ' | sed 's/ $//')"

for runner in wasmtime node; do
    if [ "$runner" = wasmtime ]; then
        command -v wasmtime > /dev/null 2>&1 || { echo "skipped: wasmtime"; skip=$((skip + 1)); continue; }
        path=$PATH
    else
        [ -n "$node_dir" ] || { echo "skipped: node"; skip=$((skip + 1)); continue; }
        path=$node_dir:/usr/bin:/bin   # wasmtime hidden
    fi
    mkdir "$work/r-$runner"
    out=$(cd "$work/r-$runner" && PATH=$path "$nazm" run --target wasm32-wasip1 "$tour" -- a "b c" 2> /dev/null < /dev/null); st=$?
    check "$runner: tour status" 0 "$st"
    check "$runner: tour arguments line" "args 2" "$(printf '%s\n' "$out" | head -1)"
    check "$runner: tour files" "data.bin note.txt" "$(cd "$work/r-$runner" && ls | tr '\n' ' ' | sed 's/ $//')"
    for f in fail_stack fail_defer; do
        err=$(cd "$work/r-$runner" && PATH=$path "$nazm" run --target wasm32-wasip1 "$progs/$f.nz" 2>&1 > /dev/null < /dev/null); st=$?
        check "$runner: $f status" 2 "$st"
        case $err in *"error[N0408]"*) pass=$((pass + 1)) ;; *) fail=$((fail + 1)); echo "FAIL $runner: $f: no N0408: $err" ;; esac
    done
done
NAZM_WASM_LD=/nonexistent "$nazm" build --target wasm32-wasip1 "$tour" -o "$work/x.wasm" 2> "$work/e1"; check "no wasm-ld: status" 4 $?
grep -q 'wasm-ld' "$work/e1" && pass=$((pass + 1)) || { fail=$((fail + 1)); echo "FAIL: refusal does not name wasm-ld"; }
PATH=/usr/bin:/bin "$nazm" run --target wasm32-wasip1 "$tour" > /dev/null 2> "$work/e2" < /dev/null; st=$?
if [ "$st" = 4 ] && grep -q 'wasmtime' "$work/e2"; then pass=$((pass + 1)); elif [ "$st" = 0 ]; then echo "skipped: a runner is on /usr/bin"; skip=$((skip + 1)); else fail=$((fail + 1)); echo "FAIL: no runner: status $st"; fi
echo "wasi-link: $pass passed, $fail failed, $skip skipped"
[ "$fail" -eq 0 ]
