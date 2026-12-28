#!/bin/bash
# The byte scan (`toolchain/pipeline/scan.nz`, `ops.nz`'s `str_scan`, the runtime's `nz.str_scan`): a loop
# `while i < m && str_byte(s, i) != b { i = i + 1; }` becomes one call, and does what the loop did. The frozen
# Rust seed has no such rewrite, so this is held here and not by build.sh's comparison.
#
#     toolchain/commands/tests/scan.sh BIN WORK [FLAG...]
#
# BIN holds a Nazm-built `nazm`, `pl` (its pipeline) and `cg` (its code generator), the names
# toolchain/selfbuild/programs.txt gives them; WORK is a new directory; FLAG... are the self-build's backend
# and target (`--backend nazm --target T`): the backend is ignored (both are run below), the target kept.
# The program is toolchain/commands/tests/scan/find.nz, and `plain`: the same file with each `i = i + 1` written
# `i = 1 + i`, which is not the idiom, every line and column where it was.
#
# The cases:
#   calls      at `--opt-level 2`, `find` and `find_space` call `nz.str_scan`, no `near_*` function does, and
#              nothing in `plain` does
#   same MODE  (the host's own target only) at -O2 and -O0 on LLVM and at -O2 on nzcg, for each argument list
#              below, the program and `plain` print, fail and exit the same, and as find.expected says: scans
#              that end at a byte, at the limit and at the string's end, and the index failures (`N0405`) at a
#              negative start, past the end, and on an empty string
#
# Prints `scan: ok CASE`, `scan: FAILED CASE: why` or `scan: skipped CASE: why` for each, then `scan: N passed,
# M failed, K skipped`; exit 0 only when none failed. The driver and the programs run as
# `toolchain/lib/stage.sh` runs a Nazm-built program (contained, or one `host-run` at a time on the macOS
# host). No timing.
set -u
[ $# -ge 2 ] || { printf 'usage: %s BIN WORK [FLAG...]\n' "$0" >&2; exit 2; }
bin=$1 work=$2
shift 2
root=$(CDPATH= cd -- "$(dirname -- "$0")/../../.." && pwd)
stage_name=scan
. "$root/toolchain/lib/stage.sh"
stage_init "$root"
for p in nazm pl cg; do [ -x "$bin/$p" ] || { echo "scan: $bin/$p is missing" >&2; exit 2; }; done
bin=$(CDPATH= cd -- "$bin" && pwd)
mkdir -p "$work" && work=$(CDPATH= cd -- "$work" && pwd)
src="$root/toolchain/commands/tests/scan"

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
ok() { passed=$((passed + 1)); printf 'scan: ok %s\n' "$1"; }
no() { failed=$((failed + 1)); printf 'scan: FAILED %s: %s\n' "$1" "$2"; }
skip() { skipped=$((skipped + 1)); printf 'scan: skipped %s: %s\n' "$1" "$2"; }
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

# `scans DIR FN`: how many calls of `nz.str_scan` the program's own function FN makes, over the units in DIR.
scans() {
    find "$1" -name '*.ll' -exec cat {} + | awk -v p="@nz.m.find_2Enz.$2" \
        '/^define /{ mine = index($0, p "(") > 0 || index($0, p "\"") > 0 } /^}/{ mine = 0 } mine && /call .*@nz\.str_scan\(/' | wc -l | tr -d ' '
}

mkdir -p "$work/plain"
sed 's/i = i + 1;/i = 1 + i;/' "$src/find.nz" > "$work/plain/find.nz"

build ir "$src/find.nz" --opt-level 2 --emit-ir --objects objs
build ir-plain "$work/plain/find.nz" --opt-level 2 --emit-ir --objects objs
bad=""
if [ ! -d "$work/ir/objs" ] || [ ! -d "$work/ir-plain/objs" ]; then bad="the build made no objects: $(err ir) $(err ir-plain)"
else
    for spec in find:1 find_space:1 near_through:0 near_step:0 near_equal:0 near_other:0 near_two:0; do
        fn=$(printf %s "${spec%%:*}" | sed 's/_/_5F/g') want=${spec#*:}
        grep -rqE "^define .*@nz\.m\.find_2Enz\.$fn\(" "$work/ir" || { bad="no function $fn in the units"; break; }
        got=$(scans "$work/ir" "$fn")
        [ "$got" = "$want" ] || { bad="$fn makes $got calls of nz.str_scan, $want expected"; break; }
        got=$(scans "$work/ir-plain" "$fn")
        [ "$got" = 0 ] || { bad="$fn, not the idiom, makes $got calls of nz.str_scan"; break; }
    done
fi
if [ -z "$bad" ]; then ok calls; else no calls "$bad"; fi

# TEXT|FROM|LIMIT, the program's arguments.
cases="ab cd|0|5
ab|0|5
ab|-1|5
ab|3|5
abc|1|-3
a b|0|9
abcdefghijklmnopqrstuvwxyz |2|40
abcdefghijklmnopqrstuvwxyz|2|40
abcdefghij|-5|-9
|0|1
|0|0
abcdefgh|0|8
abcdefgh|0|9"

for mode in O2 O0 nzcg; do
    if [ -n "$target" ] && [ "$target" != "$host" ]; then skip "same $mode" "the target $target is not this host's"; continue; fi
    case $mode in O2) how="--opt-level 2" ;; O0) how="--opt-level 0" ;; nzcg) how="--opt-level 2 --backend nazm" ;; esac
    bad=""
    for side in find plain; do
        if [ $side = find ]; then f="$src/find.nz"; else f="$work/plain/find.nz"; fi
        # shellcheck disable=SC2086
        build "$mode-$side" "$f" -o prog $how
        d="$work/$mode-$side"
        if [ ! -x "$d/prog" ]; then bad="the build ($side) made no executable: $(err "$mode-$side")"; break; fi
        while IFS='|' read -r text from limit; do
            printf -- '-- [%s] %s %s\n' "$text" "$from" "$limit"
            (cd "$d" && "$STAGE_RUN" 60 ./prog "$text" "$from" "$limit" < /dev/null > run.out 2> run.err; echo "status $?" >> run.out)
            sed "s|$work/plain/find.nz|find.nz|g; s|$src/find.nz|find.nz|g" "$d/run.out" "$d/run.err"
        done > "$d/run.all" <<< "$cases"
    done
    if [ -z "$bad" ]; then
        if ! cmp -s "$work/$mode-plain/run.all" "$src/find.expected"; then bad="the plain loop is not as find.expected says: $(diff "$src/find.expected" "$work/$mode-plain/run.all" | head -4 | tr '\n' ' ')"
        elif ! cmp -s "$work/$mode-find/run.all" "$src/find.expected"; then bad="the scan is not as find.expected says: $(diff "$src/find.expected" "$work/$mode-find/run.all" | head -4 | tr '\n' ' ')"; fi
    fi
    if [ -z "$bad" ]; then ok "same $mode"; else no "same $mode" "$bad"; fi
done

printf 'scan: %s passed, %s failed, %s skipped\n' "$passed" "$failed" "$skipped"
[ "$failed" -eq 0 ]
