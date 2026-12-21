#!/bin/bash
# 0.13 M2 (decision H2): `nazm build` at `-O0` generates with Nazm's own code generator (`nzcg`) when the program is large
# (its Core IR is at least `bd_sized_threshold` bytes) and nobody asked otherwise, and a second build of a program with the
# caches filled does less work than the first.
#
#     toolchain/commands/tests/default-backend.sh [FILE.nz ...]
#
# Built and run as `build.sh` does (the checkout's `nazm` builds the Nazm `nazm`, `nazm-pipeline` and `nzcg` with a heap
# limit of at most 2 GiB; every Nazm-built program, the builds included, runs through `host-run`, one at a time). Four parts:
#
#   choice     which backend a build gets (the provenance document names it): by default at `-O0` `llvm` for a small
#              program (hello) and `nazm` for a large one (the words benchmark), and the trace says which and why;
#              `llvm` for `--backend llvm`, `NAZM_BACKEND=llvm`, `--opt-level 1` and up, `--debug`, `--release`, `--emit-ir`; an
#              explicit `--backend nazm` beats `NAZM_BACKEND=llvm`; a `NAZM_BACKEND` that names no backend is refused (5)
#   same       for every input (by default `tests/compat/v1/run/*.nz`, its directories' `main.nz`, `tests/compat/v1/trap/*.nz`
#              and the code generator's own programs), the `--backend nazm` build and `--backend llvm` build, each with
#              `--heap-limit 64M`, run with empty standard input: standard output, standard error and the exit status
#              are the same. An input either build refuses is counted apart, never as agreeing
#   work       the work counts, not times, of the large program with the default backend: `NAZM_BUILD_TRACE=1` writes a line for each process a build starts, and for the
#              stage memo's answers. A build with empty caches starts the code generator, compiles the runtime's units and
#              makes the runtime's contract (one `runtime-abi made`); the same build again starts no generator and no
#              compile, makes nothing (`runtime-abi remembered`) and starts fewer processes. The same holds for
#              `--backend llvm`
#   fallback   a generator that refuses every program: a build of a large program nobody chose the backend of goes to LLVM and
#              succeeds, one that named `--backend nazm` is refused
#
# Prints a line for each failure, then `default-backend: N agree, M differ, K refused`. Exit status 0 only when nothing differs.
set -u
stage_name=default-backend
. "$(dirname "$0")/../../lib/stage.sh"
stage_init "$(cd "$(dirname "$0")/../../.." && pwd)"
ROOT=$stage_root
NAZM=${NAZM:-$(stage_checkout_nazm "$ROOT")}
OUT=${DEFAULT_BACKEND_OUT:-${TMPDIR:-/tmp}/nazm-default-backend}
rm -rf "$OUT"
mkdir -p "$OUT/bin" && OUT=$(cd "$OUT" && pwd -P)
for p in nazm:toolchain/commands/nazm.nz nazm-pipeline:toolchain/pipeline/main.nz nzcg:toolchain/codegen/main.nz; do
    name=${p%%:*}
    if ! stage_build "$NAZM" "$ROOT/${p#*:}" -o "$OUT/bin/$name" > "$OUT/bin/$name.log" 2>&1; then
        echo "default-backend: $name did not build:"
        cat "$OUT/bin/$name.log"
        exit 2
    fi
done
failed=0
fail() { echo "FAIL     $*"; failed=$((failed + 1)); }

# `gen DIR STORE STDOUT STDERR ARGS...`: the Nazm `nazm` in DIR with the cache directory STORE, asked again while another
# checkout's `host-run` is the one running. The exit status is left in `$gen_status`.
gen() {
    g_dir=$1
    g_store=$2
    g_out=$3
    g_err=$4
    shift 4
    g_tries=0
    while :; do
        (cd "$g_dir" && NAZM_LIBRARY="$ROOT/library" NAZM_PIPELINE="$OUT/bin/nazm-pipeline" NAZM_NZCG="${GEN_NZCG:-$OUT/bin/nzcg}" \
            NAZM_CACHE_DIR="$g_store" "$STAGE_RUN" 900 "$OUT/bin/nazm" "$@" > "$g_out" 2> "$g_err")
        gen_status=$?
        if [ "$gen_status" -ne 0 ] && [ "$g_tries" -lt 900 ] && grep -q 'another-stage-running' "$g_err"; then
            g_tries=$((g_tries + 1))
            sleep 2
            continue
        fi
        break
    done
}

hello=$OUT/hello.nz
printf 'fn main() -> Int {\n    print("hello")\n    0\n}\n' > "$hello"
big=$ROOT/bench/compare/nazm/words.nz

# --- choice -----------------------------------------------------------------------------------------------------------
C=$OUT/choice
mkdir -p "$C"
# `chose NAME EXPECT [ENV=VALUE...] -- ARGS...`: the backend the provenance document of `nazm build ARGS... hello.nz` names.
chose() {
    c_name=$1
    c_expect=$2
    shift 2
    c_env=()
    while [ "$1" != -- ]; do c_env+=("$1"); shift; done
    shift
    rm -f "$C/p.json" "$C/prog" "$C/prog.o"*
    (
        for kv in ${c_env[@]+"${c_env[@]}"}; do export "${kv?}"; done
        gen "$C" "$C/store" "$C/out" "$C/err" build --provenance "$C/p.json" "$@" "${c_src:-$hello}" -o "$C/prog"
        echo "$gen_status" > "$C/status"
    )
    c_status=$(cat "$C/status")
    if [ "$c_expect" = refused ]; then
        [ "$c_status" = 5 ] || fail "choice [$c_name]: expected the usage refusal (5), got $c_status: $(head -c 200 "$C/err")"
        return
    fi
    if [ "$c_status" != 0 ]; then fail "choice [$c_name]: the build failed ($c_status): $(head -c 300 "$C/err")"; return; fi
    c_got=$(python3 -c "import json,sys; print(json.load(open(sys.argv[1]))['backend']['name'])" "$C/p.json" 2> /dev/null || echo none)
    [ "$c_got" = "$c_expect" ] || fail "choice [$c_name]: expected $c_expect, the build used $c_got"
}
chose default llvm --
c_src=$big
chose default-large nazm --
# The trace records the choice and its reason.
(export NAZM_BUILD_TRACE=1; gen "$C" "$C/store-t" "$C/out" "$C/err" build "$big" -o "$C/prog")
grep -q 'build-trace: backend nazm: the program.s Core IR is [0-9]* bytes, at least' "$C/err" || fail "choice [trace-large]: the trace does not say why nzcg was chosen: $(head -c 300 "$C/err")"
c_src=
(export NAZM_BUILD_TRACE=1; gen "$C" "$C/store-t2" "$C/out" "$C/err" build "$hello" -o "$C/prog")
grep -q 'build-trace: backend llvm: the program.s Core IR is [0-9]* bytes, under' "$C/err" || fail "choice [trace-small]: the trace does not say why llvm was chosen: $(head -c 300 "$C/err")"
chose backend-llvm llvm -- --backend llvm
chose backend-nazm nazm -- --backend nazm
chose env-llvm llvm NAZM_BACKEND=llvm --
chose env-nazm nazm NAZM_BACKEND=nazm --
chose flag-over-env nazm NAZM_BACKEND=llvm -- --backend nazm
chose env-bogus refused NAZM_BACKEND=cranelift --
chose opt0 llvm -- --opt-level 0
c_src=$big
chose opt0-large nazm -- --opt-level 0
chose large-debug llvm -- --debug
c_src=
chose opt1 llvm -- --opt-level 1
chose opt2 llvm -- --opt-level 2
chose debug llvm -- --debug
chose release llvm -- --release
chose emit-ir llvm -- --emit-ir
chose lib llvm -- --lib
c_src=$big
chose lib-large nazm -- --lib
c_src=

# --- fallback ---------------------------------------------------------------------------------------------------------
# A generator that refuses every program (a stage of this file's own: it says what `nzcg` says and ends with 3): a build nobody
# chose the backend of goes to LLVM and succeeds; one that chose `nazm` is refused (N0101, status 1).
F=$OUT/fallback
mkdir -p "$F/proj"
printf 'fn main(io: IoCap) -> Int ! { io } {\n    let what = str_concat("nzcg: refused: a construct the test ", int_to_str(os_pid()) + " generator refuses")\n    eprint(what + "\\n")\n    exit_with(3)\n    0\n}\n' > "$F/refuser.nz"
if ! stage_build "$NAZM" "$F/refuser.nz" -o "$F/refuser" > "$F/refuser.log" 2>&1; then
    fail "fallback: the refusing generator did not build: $(head -c 300 "$F/refuser.log")"
else
    for ask in default explicit; do
        flags=()
        [ "$ask" = explicit ] && flags=(--backend nazm)
        rm -rf "$F/proj/.nazm" "$F/store" "$F/proj/p.json"
        (GEN_NZCG="$F/refuser" gen "$F/proj" "$F/store" "$F/$ask.out" "$F/$ask.err" build --provenance p.json ${flags[@]+"${flags[@]}"} "$big" -o "$F/proj/prog"
            echo "$gen_status" > "$F/$ask.status")
        st=$(cat "$F/$ask.status")
        if [ "$ask" = default ]; then
            [ "$st" = 0 ] || { fail "fallback [default]: the build failed ($st): $(head -c 300 "$F/$ask.err")"; continue; }
            got=$(python3 -c "import json,sys; print(json.load(open(sys.argv[1]))['backend']['name'])" "$F/proj/p.json" 2> /dev/null || echo none)
            [ "$got" = llvm ] || fail "fallback [default]: expected llvm after the generator's refusal, the build used $got"
        else
            [ "$st" = 1 ] && grep -q 'N0101' "$F/$ask.err" || fail "fallback [explicit]: expected the N0101 refusal (1), got $st: $(head -c 300 "$F/$ask.err")"
        fi
    done
fi

# --- same -------------------------------------------------------------------------------------------------------------
agree=0
differ=0
refused=0
if [ $# -gt 0 ]; then
    inputs=("$@")
else
    inputs=()
    for f in "$ROOT"/tests/compat/v1/run/*.nz "$ROOT"/tests/compat/v1/trap/*.nz "$ROOT"/toolchain/codegen/tests/programs/*.nz "$ROOT"/bench/compare/nazm/fib.nz; do
        [ -f "$f" ] && inputs+=("$f")
    done
    for d in "$ROOT"/tests/compat/v1/run/*/; do
        [ -f "$d/main.nz" ] && inputs+=("$d/main.nz")
    done
fi
for src in "${inputs[@]}"; do
    case $src in /*) ;; *) src=$PWD/$src ;; esac
    rel=${src#"$ROOT"/}
    name=$(echo "$rel" | tr '/.' '__')
    W=$OUT/same/$name
    rm -rf "$W"
    mkdir -p "$W/d" "$W/l"
    # A program with C beside it needs `--link`, which stays on LLVM: not this comparison's.
    if [ -f "${src%.nz}.c" ]; then refused=$((refused + 1)); continue; fi
    gen "$W/d" "$W/store-d" "$W/d.out" "$W/d.err" build --backend nazm --heap-limit 64M "$src" -o "$W/d/prog"
    d_status=$gen_status
    gen "$W/l" "$W/store-l" "$W/l.out" "$W/l.err" build --backend llvm --heap-limit 64M "$src" -o "$W/l/prog"
    l_status=$gen_status
    if [ "$d_status" != 0 ] || [ "$l_status" != 0 ]; then
        if [ "$d_status" = "$l_status" ] && cmp -s "$W/d.err" "$W/l.err"; then
            refused=$((refused + 1))   # both refuse it, in the same words
        else
            echo "differ   $rel: the default build ended $d_status and the LLVM build $l_status"
            differ=$((differ + 1))
        fi
        continue
    fi
    for side in d l; do
        (cd "$W/$side" && NAZM_MEMORY_REPORT=1 "$STAGE_RUN" 120 "$W/$side/prog" > "$W/$side.run.out" 2> "$W/$side.run.err" < /dev/null
            echo $? > "$W/$side.run.status")
    done
    # How deep a program gets before the stack is exhausted depends on the frames' size, which differs between the backends
    # (`fail_stack.nz` says so): the memory report on standard error counts what it allocated on the way, so only its
    # standard output and exit status are compared.
    err_same=0
    cmp -s "$W/d.run.err" "$W/l.run.err" && err_same=1
    case $rel in */fail_stack.nz) err_same=1 ;; esac
    if cmp -s "$W/d.run.out" "$W/l.run.out" && [ "$err_same" = 1 ] && cmp -s "$W/d.run.status" "$W/l.run.status"; then
        agree=$((agree + 1))
    else
        echo "differ   $rel: standard output, standard error or the exit status (default $(cat "$W/d.run.status"), llvm $(cat "$W/l.run.status"))"
        differ=$((differ + 1))
    fi
    rm -rf "$W/d" "$W/l" "$W/store-d" "$W/store-l"
done

# --- work -------------------------------------------------------------------------------------------------------------
# `counts FILE PATTERN`: how many lines of FILE match PATTERN.
counts() { grep -cE "$2" "$1" || true; }
for mode in default llvm; do
    flags=()
    [ "$mode" = llvm ] && flags=(--backend llvm)
    K=$OUT/work-$mode
    rm -rf "$K"
    mkdir -p "$K/proj"
    # Fresh caches, then the filled ones, with the trace on.
    for round in cold warm; do
        (export NAZM_BUILD_TRACE=1; gen "$K/proj" "$K/store" "$K/$round.out" "$K/$round.err" build ${flags[@]+"${flags[@]}"} "$big" -o "$K/proj/prog"
            echo "$gen_status" > "$K/$round.status")
        [ "$(cat "$K/$round.status")" = 0 ] || fail "work [$mode $round]: the build failed: $(head -c 300 "$K/$round.err")"
        t=$K/$round.err
        eval "${round}_spawns=$(counts "$t" 'build-trace: spawn ')"
        eval "${round}_compiles=$(counts "$t" 'build-trace: spawn clang .* -c -o')"
        eval "${round}_generators=$(counts "$t" 'build-trace: spawn nzcg ')"
        eval "${round}_stores=$(counts "$t" 'build-trace: spawn nazm-pipeline .* (put|llvm-put) ')"
        eval "${round}_made=$(counts "$t" 'build-trace: runtime-abi made')"
        eval "${round}_remembered=$(counts "$t" 'build-trace: runtime-abi remembered')"
    done
    echo "work [$mode]: cold $cold_spawns processes ($cold_generators generator, $cold_compiles compiles, $cold_stores stores, contract made $cold_made), warm $warm_spawns ($warm_generators generator, $warm_compiles compiles, $warm_stores stores, contract made $warm_made, remembered $warm_remembered)"
    [ "$cold_made" = 1 ] || fail "work [$mode]: a build with empty caches made the runtime's contract $cold_made times, not once"
    [ "$warm_made" = 0 ] && [ "$warm_remembered" = 1 ] || fail "work [$mode]: the second build made the contract $warm_made times and remembered it $warm_remembered"
    [ "$warm_generators" = 0 ] || fail "work [$mode]: the second build started the code generator $warm_generators times"
    [ "$warm_compiles" = 0 ] || fail "work [$mode]: the second build compiled $warm_compiles units"
    [ "$warm_stores" = 0 ] || fail "work [$mode]: the second build filed $warm_stores stores"
    [ "$warm_spawns" -lt "$cold_spawns" ] || fail "work [$mode]: the second build started $warm_spawns processes, the first $cold_spawns"
    [ "$mode" = llvm ] || [ "$cold_generators" = 1 ] || fail "work [$mode]: the first build started the code generator $cold_generators times"
    [ "$cold_compiles" -gt 0 ] || fail "work [$mode]: the first build compiled nothing, so the comparison shows nothing"
done

echo "default-backend: $agree agree, $((differ + failed)) differ, $refused refused"
[ $((differ + failed)) -eq 0 ]
