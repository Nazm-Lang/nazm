#!/usr/bin/env bash
# The cases of `tests/language/cases` (README.md): run.sh NAZM [NAME...]
# NAZM_PIPELINE, NAZM_NZCG and NAZM_LIBRARY are the caller's, as `nazm build` reads them.
set -u
here=$(cd "$(dirname "$0")" && pwd)
nazm=$1; shift
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
export NAZM_LIBRARY="${NAZM_LIBRARY:-$here/../../library}"
# Else a program writes its `main`'s result after its output, as the suites against the seed want.
unset NAZM_RESULT_REPORT
# One case, its failures on standard output.
one() {
    local name=$1 source="$here/cases/$1.nz" got="$work/$1"
    if [ -e "$here/cases/$name.err" ]; then
        "$nazm" check "$source" 2> "$got.text" > "$got.stdout" && echo "FAILED $name: not refused"
        tr -d '\r' < "$got.text" | sed -nE -e 's/^error\[(N[0-9]+)\].*/\1/p' -e 's/^ *--> .*:([0-9]+:[0-9]+)$/\1/p' | paste -d ' ' - - > "$got.errors"
        diff "$here/cases/$name.err" "$got.errors" || echo "FAILED $name: other errors (above)"
        return
    fi
    "$nazm" core-ir --json --with-sources "$source" > "$got.cir" 2> /dev/null
    if [ -n "${NAZM_PIPELINE:-}" ]; then
        # The MIR validator against its mutants (`toolchain/pipeline/mutants.nz`), which hold what only these programs have.
        "$NAZM_PIPELINE" mutants "$got.cir" > "$got.mutants" 2>&1 || { echo "FAILED $name: the validator misses a mutant"; grep '^missed' "$got.mutants" | head -5; }
    fi
    "$nazm" fmt --check "$source" > "$got.fmt" 2>&1 || echo "FAILED $name: not as \`nazm fmt\` writes it"
    for how in interpret llvm nazm; do
        if [ $how != interpret ]; then export NAZM_MEMORY_REPORT=1; else unset NAZM_MEMORY_REPORT; fi
        if [ $how = interpret ]; then
            "$nazm" run --interpret "$source" > "$got.$how" 2> "$got.$how.err" < /dev/null
        else
            "$nazm" build --backend $how "$source" -o "$got-$how.exe" > /dev/null 2> "$got.$how.err" && "$got-$how.exe" > "$got.$how" 2>> "$got.$how.err" < /dev/null
        fi || { echo "FAILED $name, $how: ended with a failure"; head -5 "$got.$how.err"; }
        # What the program allocated it gave back, when it counted that.
        grep '^nazm-memory:' "$got.$how.err" | grep -qE 'live=[1-9]' && { echo "FAILED $name, $how: storage never given back"; grep '^nazm-memory:' "$got.$how.err"; }
        tr -d '\r' < "$got.$how" | diff "$here/cases/$name.out" - || echo "FAILED $name, $how: wrote something else (above)"
    done
}
names=("$@")
[ $# -gt 0 ] || for f in "$here"/cases/*.nz; do names+=("$(basename "$f" .nz)"); done
# Four at a time.
ran=0
for name in "${names[@]}"; do
    one "$name" > "$work/$name.said" 2>&1 &
    ran=$((ran + 1)); [ $((ran % 4)) -ne 0 ] || wait
done
wait
cat "$work"/*.said
failed=$(cat "$work"/*.said | grep -c '^FAILED')
echo "language: $ran cases, $failed failures"
[ "$failed" -eq 0 ]
