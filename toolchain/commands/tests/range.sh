#!/bin/bash
# The range analysis (`toolchain/pipeline/range.nz`): an overflow or bounds check proved never to fail is
# removed from the units' LIR, and a check that can fail stays where it was, failing as before. `nazm build
# --no-range-hoist` (the pipeline's `--no-range-hoist`) leaves every check in; so does -O0, where the text
# stays the seed's (the frozen Rust seed has no such pass, so this is held here and not by build.sh).
#
#     toolchain/commands/tests/range.sh BIN WORK [FLAG...]
#
# BIN holds a Nazm-built `nazm`, `pl` (its pipeline) and `cg` (its code generator), the names
# toolchain/selfbuild/programs.txt gives them; WORK is a new directory; FLAG... are the self-build's backend
# and target (`--backend nazm --target T`): the backend is ignored (both are run below), the target kept.
# The programs are toolchain/commands/tests/range/*.nz.
#
# The cases, for each program:
#   removed   built `--opt-level 2` with and without the analysis, the program's own functions call the
#             overflow-checked operations and the index failure as many fewer times as the list below says
#             (each program's count, exactly: a weaker analysis and a bolder one both fail it)
#   same      (the host's own target only) built `--opt-level 2` with and without the analysis on the LLVM
#             backend, with and without it on nzcg (`--backend nazm --opt-level 2`), and at -O0, the program
#             prints, fails and exits the same in all five, and as NAME.expected says: its output, `status
#             N`, then its standard error — the failing programs fail at the same index, place and
#             diagnostic (`N0405`, `N0400`) whatever was removed around them
# and once:
#   none at -O0   every unit of a -O0 build is the text of a `--no-range-hoist` build, byte for byte
#   none on LLVM  so is every unit of an `--opt-level 2` build on the LLVM backend, where the analysis is off
#             unless `--range-hoist` (hidden) asks for it, as the cases above do: LLVM removes the checks itself
#
# Prints `range: ok CASE NAME`, `range: FAILED CASE NAME: why` or `range: skipped CASE NAME: why` for each,
# then `range: N passed, M failed, K skipped`; exit 0 only when none failed. The driver and the programs
# run as `toolchain/lib/stage.sh` runs a Nazm-built program (contained, or one `host-run` at a time on the
# macOS host). No timing.
set -u
[ $# -ge 2 ] || { printf 'usage: %s BIN WORK [FLAG...]\n' "$0" >&2; exit 2; }
bin=$1 work=$2
shift 2
root=$(CDPATH= cd -- "$(dirname -- "$0")/../../.." && pwd)
stage_name=range
. "$root/toolchain/lib/stage.sh"
stage_init "$root"
for p in nazm pl cg; do [ -x "$bin/$p" ] || { echo "range: $bin/$p is missing" >&2; exit 2; }; done
bin=$(CDPATH= cd -- "$bin" && pwd)
mkdir -p "$work" && work=$(CDPATH= cd -- "$work" && pwd)
src="$root/toolchain/commands/tests/range"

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
ok() { passed=$((passed + 1)); printf 'range: ok %s\n' "$1"; }
no() { failed=$((failed + 1)); printf 'range: FAILED %s: %s\n' "$1" "$2"; }
skip() { skipped=$((skipped + 1)); printf 'range: skipped %s: %s\n' "$1" "$2"; }
err() { tr '\n' ' ' < "$work/$1/err" | head -c 400; }

# `build NAME FILE [FLAG...]`: FILE built in WORK/NAME (its standard streams in out and err).
build() {
    n=$1 f=$2
    shift 2
    rm -rf "${work:?}/$n"
    mkdir -p "$work/$n"
    (cd "$work/$n" && env NAZM_LIBRARY="$root/library" NAZM_PIPELINE="$bin/pl" NAZM_NZCG="$bin/cg" \
        "$STAGE_RUN" 600 "$bin/nazm" build --no-cache ${heap[@]+"${heap[@]}"} ${flags[@]+"${flags[@]}"} "$@" "$f" \
        > "$work/$n/out" 2> "$work/$n/err" < /dev/null)
}

# `checks DIR PREFIX`: how many overflow-checked operations and index failures the functions whose symbols
# begin with PREFIX call, over the LLVM units in DIR.
checks() {
    total=0
    for u in $(find "$1" -name '*.ll' | sort); do
        k=$(awk -v p="$2" '/^define /{ mine = index($0, "@" p) > 0 } /^}/{ mine = 0 } mine && (/with\.overflow\.i64\(/ || /call [a-z ]*void @nz\.h\.fail\.index\(/)' "$u" | wc -l | tr -d ' ')
        total=$((total + k))
    done
    echo "$total"
}

# NAME:REMOVED — how many checks of each program's own functions the analysis removes.
for spec in fixed:12 negative:5 atlen:1 pastlen:3 wrap:1 minimum:2 product:2 sequence:5; do
    name=${spec%%:*} want=${spec#*:}
    f="$src/$name.nz"
    prefix="nz.m.${name}_2Enz."
    build "$name-on" "$f" --opt-level 2 --emit-ir --objects objs --range-hoist
    build "$name-off" "$f" --opt-level 2 --emit-ir --objects objs --no-range-hoist
    if [ ! -d "$work/$name-on/objs" ] || [ ! -d "$work/$name-off/objs" ]; then
        no "removed $name" "the build made no objects: $(err "$name-on") $(err "$name-off")"
    else
        on=$(checks "$work/$name-on" "$prefix")
        off=$(checks "$work/$name-off" "$prefix")
        got=$((off - on))
        if [ "$got" = "$want" ]; then ok "removed $name"; else no "removed $name" "$got of $off checks removed, $want expected"; fi
    fi

    if [ -n "$target" ] && [ "$target" != "$host" ]; then skip "same $name" "the target $target is not this host's"; continue; fi
    bad=""
    sides="llvm-on llvm-off nzcg-on nzcg-off o0"
    for side in $sides; do
        case $side in
            llvm-on) build "$name-$side" "$f" -o prog --opt-level 2 --range-hoist ;;
            llvm-off) build "$name-$side" "$f" -o prog --opt-level 2 --no-range-hoist ;;
            nzcg-on) build "$name-$side" "$f" -o prog --opt-level 2 --backend nazm ;;
            nzcg-off) build "$name-$side" "$f" -o prog --opt-level 2 --backend nazm --no-range-hoist ;;
            o0) build "$name-$side" "$f" -o prog ;;
        esac
        d="$work/$name-$side"
        if [ ! -x "$d/prog" ]; then bad="the build ($side) made no executable: $(err "$name-$side")"; break; fi
        (cd "$d" && "$STAGE_RUN" 60 ./prog > run.out 2> run.err < /dev/null; echo "status $?" >> run.out)
        cat "$d/run.out" "$d/run.err" > "$d/run.all"
    done
    if [ -z "$bad" ]; then
        for side in $sides; do
            if ! cmp -s "$work/$name-$side/run.all" "$src/$name.expected"; then
                bad="built $side, the program is not as $name.expected says: $(diff "$src/$name.expected" "$work/$name-$side/run.all" | head -4 | tr '\n' ' ')"
                break
            fi
        done
    fi
    if [ -z "$bad" ]; then ok "same $name"; else no "same $name" "$bad"; fi
done

# At -O0 (the default) `nazm build` leaves the analysis out: the text is the seed's, as the comparisons need. On
# the LLVM backend it leaves it out at every level.
for level in 0 2; do
    case $level in 0) case_name="none at -O0" ;; 2) case_name="none on LLVM" ;; esac
    build "plain$level" "$src/fixed.nz" --opt-level "$level" --emit-ir --objects objs
    build "plain$level-off" "$src/fixed.nz" --opt-level "$level" --emit-ir --objects objs --no-range-hoist
    bad=""
    if [ ! -d "$work/plain$level/objs" ] || [ ! -d "$work/plain$level-off/objs" ]; then bad="the build made no objects: $(err "plain$level")"
    else
        for u in $(cd "$work/plain$level-off" && find . -name '*.ll' | sort); do
            if ! cmp -s "$work/plain$level/$u" "$work/plain$level-off/$u"; then bad="$u differs"; break; fi
        done
    fi
    if [ -z "$bad" ]; then ok "$case_name"; else no "$case_name" "$bad"; fi
done

printf 'range: %s passed, %s failed, %s skipped\n' "$passed" "$failed" "$skipped"
[ "$failed" -eq 0 ]
