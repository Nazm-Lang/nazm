#!/bin/bash
# The conformance corpus held to what it says, by the Nazm `nazm` alone (bootstrap removal, step R3).
#
#     toolchain/commands/tests/conformance.sh
#
# Two things the other suites only compare with the Rust seed, never with the corpus's own words:
#
#   modules  Each `compiler/conformance/modules/NAME/` is a multi-module program whose `main.nz` is the root and
#            whose `expected` file is what it prints. `NAZM_RESULT_REPORT=1 nazm run main.nz` (standard output
#            and error together) must equal `expected`: ownership, visibility, non-transitive imports, one
#            identity for a diamond, and the root's `main`. `nazm run --interpret` must print it too.
#   refused  Each `compiler/conformance/refused/NAME.nz` names, on its first line, the code it must be refused
#            with (`// expect: CODE`). `nazm build FILE` must refuse it with that code, and `nazm check --no-cache FILE`, where
#            it refuses (exit 1), must name it too. If the seed and the port drifted together,
#            the comparisons in `refusals.sh` would not notice; this does.
#   parity   Each `toolchain/conformance/parity/NAME.nz` is one of the 21 feature probes (closures, tasks, contracts, effects,
#            failures, FFI, modules, syntax, traits, types; `helper.nz` is the module `modules-files.nz` imports)
#            and `NAME.expected` what it prints. `NAZM_RESULT_REPORT=1 nazm run NAME.nz` (a native build; standard
#            output and error together) must equal `NAME.expected`, and end 2 where that is a run-time failure
#            (`nazm: error[...]`), 0 otherwise. Native only: the interpreter renders a failure as a diagnostic
#            and cannot call C, so `nazm test` (both legs, one expectation) does not fit three of them. Until
#            this (bootstrap removal, step R4) only the retired compiler's parity record ran them; the self-build
#            corpus legs also build them and compare with the seed's build. PARITY_DIR names another directory.
#
# The Nazm `nazm` and its pipeline are built by the checkout's `nazm` ($NAZM) with a heap limit of at most
# 2 GiB and run through `stage-run` (one `host-run` at a time on the macOS host, or contained). NAZM_PORT and
# NAZM_PIPELINE name ones already built. CONFORMANCE_DIR names a copy of the corpus (default
# compiler/conformance of this checkout); CONFORMANCE_OUT is the scratch directory.
# Prints one line per case that fails and a summary line; exits 1 when anything fails or no case ran.
set -u
stage_name=conformance
. "$(dirname "$0")/../../lib/stage.sh"
stage_init "$(cd "$(dirname "$0")/../../.." && pwd)"
ROOT=$stage_root
NAZM=${NAZM:-$(stage_checkout_nazm "$ROOT")}
CORPUS=${CONFORMANCE_DIR:-$ROOT/compiler/conformance}
PARITY=${PARITY_DIR:-$ROOT/toolchain/conformance/parity}
OUT=${CONFORMANCE_OUT:-${TMPDIR:-/tmp}/nazm-conformance}
mkdir -p "$OUT/bin" "$OUT/work"

if [ -z "${NAZM_PORT:-}" ]; then
    stage_build "$NAZM" --stack-size 256M "$ROOT/toolchain/commands/nazm.nz" -o "$OUT/bin/nazm" > "$OUT/bin/nazm.log" 2>&1 \
        || { echo "conformance: nazm did not build:"; cat "$OUT/bin/nazm.log"; exit 2; }
fi
PORT=${NAZM_PORT:-$OUT/bin/nazm}
if [ -z "${NAZM_PIPELINE:-}" ]; then
    stage_build "$NAZM" --stack-size 256M "$ROOT/toolchain/pipeline/main.nz" -o "$OUT/bin/nazm-pipeline" > "$OUT/bin/pipeline.log" 2>&1 \
        || { echo "conformance: nazm-pipeline did not build:"; cat "$OUT/bin/pipeline.log"; exit 2; }
    NAZM_PIPELINE="$OUT/bin/nazm-pipeline"
fi
if [ -z "${NAZM_NZCG:-}" ]; then
    stage_build "$NAZM" --stack-size 256M "$ROOT/toolchain/codegen/main.nz" -o "$OUT/bin/nzcg" > "$OUT/bin/nzcg.log" 2>&1 \
        || { echo "conformance: nzcg did not build:"; cat "$OUT/bin/nzcg.log"; exit 2; }
    NAZM_NZCG="$OUT/bin/nzcg"
fi
export NAZM_PIPELINE NAZM_NZCG NAZM_LIBRARY="${NAZM_LIBRARY:-$ROOT/library}"

fails=0
modules=0
refused=0
refused_by_check=0
fail() { echo "FAIL: $*"; fails=$((fails + 1)); }

# `port DEADLINE DIR ARGS...`: the port in DIR, its output and error together in $OUT/work/got, its status in $OUT/work/status.
port() {
    deadline=$1 dir=$2
    shift 2
    (cd "$dir" && NAZM_RESULT_REPORT=1 NAZM_CACHE_DIR="$OUT/work/cache" "$STAGE_RUN" "$deadline" "$PORT" "$@" > "$OUT/work/got" 2>&1 < /dev/null)
    echo $? > "$OUT/work/status"
}

for case in "$CORPUS"/modules/*/; do
    [ -f "$case/main.nz" ] || continue
    name=$(basename "$case")
    expected=$(cat "$case/expected")
    port 600 "$case" run main.nz
    got=$(cat "$OUT/work/got")
    [ "$got" = "$expected" ] || fail "modules/$name: nazm run gave '$got' (status $(cat "$OUT/work/status")), expected '$expected'"
    port 600 "$case" run --interpret main.nz
    got=$(cat "$OUT/work/got")
    [ "$got" = "$expected" ] || fail "modules/$name: nazm run --interpret gave '$got' (status $(cat "$OUT/work/status")), expected '$expected'"
    modules=$((modules + 1))
done

for case in "$CORPUS"/refused/*.nz; do
    [ -f "$case" ] || continue
    name=$(basename "$case" .nz)
    code=$(sed -n '1s#^// expect: ##p' "$case")
    if [ -z "$code" ]; then fail "refused/$name: the first line names no code"; continue; fi
    # Most refusals are the checker's. A few (an instance family that never ends) are found only when the
    # program is built: `check` accepts them. A `check` that refuses must name the code; one that accepts
    # leaves the refusal to `build`, which every case must make.
    port 300 "$(dirname "$case")" check --no-cache "$name.nz"
    case $(cat "$OUT/work/status") in
        1)
            grep -q "error\[$code\]" "$OUT/work/got" || fail "refused/$name: nazm check did not name error[$code]: $(head -c 200 "$OUT/work/got")"
            refused_by_check=$((refused_by_check + 1)) ;;
        0) ;;
        *) fail "refused/$name: nazm check ended $(cat "$OUT/work/status"), expected 1 or 0" ;;
    esac
    rm -f "$OUT/work/refused.out"
    port 600 "$(dirname "$case")" build --no-cache "$name.nz" -o "$OUT/work/refused.out"
    [ "$(cat "$OUT/work/status")" != 0 ] && [ ! -e "$OUT/work/refused.out" ] || fail "refused/$name: nazm build accepted it"
    grep -q "error\[$code\]" "$OUT/work/got" || fail "refused/$name: nazm build did not name error[$code]: $(head -c 200 "$OUT/work/got")"
    refused=$((refused + 1))
done

parity=0
for case in "$PARITY"/*.nz; do
    [ -f "$case" ] || continue
    name=$(basename "$case" .nz)
    [ "$name" = helper ] && continue
    [ -f "$PARITY/$name.expected" ] || { fail "parity/$name: no $name.expected beside it"; continue; }
    expected=$(cat "$PARITY/$name.expected")
    case $expected in "nazm: error["*) want=2 ;; *) want=0 ;; esac
    port 600 "$PARITY" run "$name.nz"
    got=$(cat "$OUT/work/got")
    status=$(cat "$OUT/work/status")
    [ "$got" = "$expected" ] && [ "$status" = "$want" ] || fail "parity/$name: nazm run gave '$got' (status $status), expected '$expected' (status $want)"
    parity=$((parity + 1))
done

echo "conformance: $modules module cases run by nazm run and run --interpret, $refused refusals named by build ($refused_by_check of them by check too), $parity parity probes run by nazm run, $fails failures"
[ "$modules" -gt 0 ] && [ "$refused" -gt 0 ] && [ "$parity" -gt 0 ] && [ "$fails" -eq 0 ]
