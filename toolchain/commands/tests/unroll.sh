#!/bin/bash
# The unroll hints (`toolchain/pipeline/unroll.nz`): a small counted loop is marked `llvm.loop.unroll.full` in
# the LLVM text, and nothing else changes. `nazm build --no-unroll-hints` (the pipeline's `--no-unroll-hints`)
# leaves the marks out; the frozen Rust seed has none, so this is held here and not by build.sh's comparison.
#
#     toolchain/commands/tests/unroll.sh BIN WORK [FLAG...]
#
# BIN holds a Nazm-built `nazm`, `pl` (its pipeline) and `cg` (its code generator), the names
# toolchain/selfbuild/programs.txt gives them; WORK is a new directory; FLAG... are the self-build's backend
# and target (`--backend nazm --target T`): the backend is ignored (the hints are the LLVM backend's), the
# target kept. The programs are toolchain/commands/tests/unroll/*.nz, built at `--opt-level 2`.
#
# The cases, for each program:
#   marks     its own functions carry the marks expected below: every counted loop of at most 16 turns in
#             pairs.nz, index.nz and overflow.nz, and none in unmarked.nz (a limit that is a parameter, 100
#             turns, a counter not stepped by a constant)
#   only      the text with the marks taken out (each `, !llvm.loop !N` and the nodes they name) is the text a
#             `--no-unroll-hints` build writes, byte for byte, every unit; and that build has no mark
#   same      (the host's own target only) each program built with and without the hints prints, fails and
#             exits the same, and as NAME.expected says: its output, `status N`, then its standard error —
#             index.nz's index check and overflow.nz's addition fail inside an unrolled loop, after the same
#             lines, with the same message and position
#
# Prints `unroll: ok CASE NAME`, `unroll: FAILED CASE NAME: why` or `unroll: skipped CASE NAME: why` for each,
# then `unroll: N passed, M failed, K skipped`; exit 0 only when none failed. The driver and the programs
# run as `toolchain/lib/stage.sh` runs a Nazm-built program (contained, or one `host-run` at a time on the
# macOS host). No timing.
set -u
[ $# -ge 2 ] || { printf 'usage: %s BIN WORK [FLAG...]\n' "$0" >&2; exit 2; }
bin=$1 work=$2
shift 2
root=$(CDPATH= cd -- "$(dirname -- "$0")/../../.." && pwd)
stage_name=unroll
. "$root/toolchain/lib/stage.sh"
stage_init "$root"
for p in nazm pl cg; do [ -x "$bin/$p" ] || { echo "unroll: $bin/$p is missing" >&2; exit 2; }; done
bin=$(CDPATH= cd -- "$bin" && pwd)
mkdir -p "$work" && work=$(CDPATH= cd -- "$work" && pwd)
src="$root/toolchain/commands/tests/unroll"

flags=()
target=""
while [ $# -gt 0 ]; do
    case $1 in
        --backend) shift 2 ;;
        --target) target=$2; flags+=(--target "$2"); shift 2 ;;
        *) flags+=("$1"); shift ;;
    esac
done
case "$(uname -s) $(uname -m)" in
    "Darwin arm64") host=aarch64-apple-darwin ;;
    "Darwin x86_64") host=x86_64-apple-darwin ;;
    "Linux aarch64") host=aarch64-unknown-linux-gnu ;;
    "Linux x86_64") host=x86_64-unknown-linux-gnu ;;
    *) host="" ;;
esac
# A WebAssembly module's heap is its host's: no heap limit there.
case "$target" in wasm32-*) heap=() ;; *) heap=(--heap-limit 256M) ;; esac

passed=0 failed=0 skipped=0
ok() { passed=$((passed + 1)); printf 'unroll: ok %s\n' "$1"; }
no() { failed=$((failed + 1)); printf 'unroll: FAILED %s: %s\n' "$1" "$2"; }
skip() { skipped=$((skipped + 1)); printf 'unroll: skipped %s: %s\n' "$1" "$2"; }
err() { tr '\n' ' ' < "$work/$1/err" | head -c 400; }

# `build NAME FILE [FLAG...]`: FILE built at `--opt-level ${OPT:-2}` in WORK/NAME (its standard streams in out and err).
build() {
    n=$1 f=$2
    shift 2
    rm -rf "${work:?}/$n"
    mkdir -p "$work/$n"
    (cd "$work/$n" && env NAZM_LIBRARY="$root/library" NAZM_PIPELINE="$bin/pl" NAZM_NZCG="$bin/cg" \
        "$STAGE_RUN" 600 "$bin/nazm" build --no-cache --opt-level "${OPT:-2}" ${heap[@]+"${heap[@]}"} ${flags[@]+"${flags[@]}"} "$@" "$f" \
        > "$work/$n/out" 2> "$work/$n/err" < /dev/null)
}

# `marks DIR PREFIX`: how many loops of the functions whose symbols begin with PREFIX the LLVM units in DIR mark
# (each unit's metadata numbers are its own).
marks() {
    total=0
    for u in $(find "$1" -name '*.ll' | sort); do
        k=$(awk -v p="$2" '/^define /{ mine = index($0, "@" p) > 0 } mine && /!llvm\.loop !/{ sub(/.*!llvm\.loop !/, ""); print }' "$u" | sort -u | wc -l | tr -d ' ')
        total=$((total + k))
    done
    echo "$total"
}

# `strip FILE`: FILE without the marks: each `, !llvm.loop !N`, and the nodes the marks name.
strip() {
    awk '/^![0-9]+ = distinct !\{![0-9]+, ![0-9]+\}$/ { next } /^![0-9]+ = !\{!"llvm\.loop\.unroll\.full"\}$/ { next }
         { sub(/, !llvm\.loop ![0-9]+$/, ""); print }' "$1"
}

for spec in pairs:8 index:2 overflow:1 unmarked:0; do
    name=${spec%%:*} want=${spec#*:}
    f="$src/$name.nz"
    prefix="nz.m.${name}_2Enz."
    build "$name-on" "$f" --emit-ir --objects objs
    build "$name-off" "$f" --emit-ir --objects objs --no-unroll-hints
    if [ ! -d "$work/$name-on/objs" ] || [ ! -d "$work/$name-off/objs" ]; then
        no "marks $name" "the build made no objects: $(err "$name-on") $(err "$name-off")"
        continue
    fi
    got=$(marks "$work/$name-on" "$prefix")
    if [ "$got" = "$want" ]; then ok "marks $name"; else no "marks $name" "$got loops marked, $want expected"; fi
    bad=""
    [ "$(marks "$work/$name-off" "")" = 0 ] || bad="the --no-unroll-hints build has marks"
    for u in $(cd "$work/$name-off" && find . -name '*.ll' | sort); do
        [ -n "$bad" ] && break
        if [ ! -f "$work/$name-on/$u" ]; then bad="$u is only in the --no-unroll-hints build"
        elif ! cmp -s <(strip "$work/$name-on/$u") "$work/$name-off/$u"; then bad="$u differs in more than its marks"; fi
    done
    [ -n "$bad" ] || [ "$(cd "$work/$name-on" && find . -name '*.ll' | wc -l)" = "$(cd "$work/$name-off" && find . -name '*.ll' | wc -l)" ] \
        || bad="the two builds wrote different units"
    if [ -z "$bad" ]; then ok "only $name"; else no "only $name" "$bad"; fi

    if [ "$name" = unmarked ]; then continue; fi
    if [ -n "$target" ] && [ "$target" != "$host" ]; then skip "same $name" "the target $target is not this host's"; continue; fi
    build "$name-on-exe" "$f" -o prog
    build "$name-off-exe" "$f" -o prog --no-unroll-hints
    bad=""
    for side in on off; do
        d="$work/$name-$side-exe"
        if [ ! -x "$d/prog" ]; then bad="the build ($side) made no executable: $(err "$name-$side-exe")"; break; fi
        (cd "$d" && "$STAGE_RUN" 60 ./prog > run.out 2> run.err < /dev/null; echo "status $?" >> run.out)
        cat "$d/run.out" "$d/run.err" > "$d/run.all"
    done
    if [ -z "$bad" ]; then
        if ! cmp -s "$work/$name-on-exe/run.all" "$work/$name-off-exe/run.all"; then bad="with and without the hints the program differs: $(diff "$work/$name-off-exe/run.all" "$work/$name-on-exe/run.all" | head -4 | tr '\n' ' ')"
        elif ! cmp -s "$work/$name-on-exe/run.all" "$src/$name.expected"; then bad="the program is not as $name.expected says: $(diff "$src/$name.expected" "$work/$name-on-exe/run.all" | head -4 | tr '\n' ' ')"; fi
    fi
    if [ -z "$bad" ]; then ok "same $name"; else no "same $name" "$bad"; fi
done

# At -O0 (the default) `nazm build` leaves the hints out: the text is the seed's, as the comparisons need.
OPT=0 build pairs-o0 "$src/pairs.nz" --emit-ir --objects objs
if [ ! -d "$work/pairs-o0/objs" ]; then no "none at -O0" "the build made no objects: $(err pairs-o0)"
elif [ "$(marks "$work/pairs-o0" "")" = 0 ]; then ok "none at -O0"
else no "none at -O0" "the -O0 build marks loops"; fi

printf 'unroll: %s passed, %s failed, %s skipped\n' "$passed" "$failed" "$skipped"
[ "$failed" -eq 0 ]
