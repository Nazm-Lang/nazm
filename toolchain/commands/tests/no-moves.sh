#!/bin/bash
# `nazm build --no-moves` (small-object-allocator, task 4.1), `nazm build --no-borrows` (region-allocation,
# design *P1*), `nazm build --no-regions` (design *R1*) and `nazm build --no-niche` (design *H*): the MIR move pass,
# the borrowed reads, the regions, or the enums without a tag, off in a build, for the A/B of what each saves. The
# flags are the pipeline's own, carried by `build.nz`; the frozen Rust seed has none, so they are held here
# and not by build.sh's comparison.
#
#     toolchain/commands/tests/no-moves.sh BIN WORK [FLAG...]
#
# BIN holds a Nazm-built `nazm`, `pl` (its pipeline) and `cg` (its code generator), the names
# toolchain/selfbuild/programs.txt gives them; WORK is a new directory; FLAG... are the self-build's
# backend and target (`--backend nazm --target T`). The self-builds run it on their last stage, inside the
# contained runner. A program with boxes (bench/compare/nazm/bintrees.nz) is built to objects, never run.
#
# The cases, for each flag:
#   differs   the objects built with the flag are not the objects built without it: the flag reached the pipeline
#   repeats   a second build without the flag gives the first one's objects: the difference is the flag's alone
#   cache     over one object store, a build with the flag after one without it (and the reverse) gets its own
#             objects, never the other's: the cached builds equal the uncached ones
#
# Prints `no-moves: ok CASE` or `no-moves: FAILED CASE: why` for each, then
# `no-moves: N passed, M failed`; exit 0 only when none failed. No timing.
set -u
[ $# -ge 2 ] || { printf 'usage: %s BIN WORK [FLAG...]\n' "$0" >&2; exit 2; }
bin=$1 work=$2
shift 2
root=$(CDPATH= cd -- "$(dirname -- "$0")/../../.." && pwd)
for p in nazm pl cg; do [ -x "$bin/$p" ] || { echo "no-moves: $bin/$p is missing" >&2; exit 2; }; done
mkdir -p "$work" && work=$(CDPATH= cd -- "$work" && pwd)
src="$root/bench/compare/nazm/bintrees.nz"
[ -f "$src" ] || { echo "no-moves: $src is missing" >&2; exit 2; }

passed=0 failed=0
ok() { passed=$((passed + 1)); printf 'no-moves: ok %s\n' "$1"; }
no() { failed=$((failed + 1)); printf 'no-moves: FAILED %s: %s\n' "$1" "$2"; }
# `build NAME STORE [FLAG...]`: the objects of the program in WORK/NAME; STORE is a cache directory, or `none`.
build() {
    n=$1 store=$2; shift 2
    rm -rf "$work/$n"
    if [ "$store" = none ]; then cache=(--no-cache); else cache=(); fi
    (cd "$work" && env NAZM_LIBRARY="$root/library" NAZM_PIPELINE="$bin/pl" NAZM_NZCG="$bin/cg" NAZM_CACHE_DIR="$work/store-$store" \
        timeout 600 "$bin/nazm" build "$@" ${cache[@]+"${cache[@]}"} --heap-limit 256M --objects "$work/$n" "$src" \
        > "$work/$n.out" 2> "$work/$n.err" < /dev/null)
}
same() { diff -r "$work/$1" "$work/$2" > /dev/null 2>&1; }
# `built NAME`: NAME's build made objects.
built() { [ -d "$work/$1" ] && [ -n "$(ls "$work/$1" 2> /dev/null)" ]; }
err() { tr '\n' ' ' < "$work/$1.err" | head -c 400; }

# `cases SWITCH`: the three cases for one switch.
cases() {
    sw=$1; shift
    build on none "$@";        built on  || { no "$sw build" "the build without the flag made no objects: $(err on)"; return; }
    build off none "$@" "$sw"; built off || { no "$sw build" "the build with the flag made no objects: $(err off)"; return; }
    if same on off; then no "$sw differs" "the objects with and without $sw are the same"; else ok "$sw differs"; fi
    build again none "$@"
    if built again && same on again; then ok "$sw repeats"; else no "$sw repeats" "two builds without the flag differ"; fi

    # One store, each side first: a build with the flag after one without it must not be given its objects.
    build c1 "one$sw" "$@";       build c2 "one$sw" "$@" "$sw"
    build c3 "two$sw" "$@" "$sw"; build c4 "two$sw" "$@"
    if built c1 && built c2 && built c3 && built c4 && same c1 on && same c2 off && same c3 off && same c4 on; then ok "$sw cache"
    else no "$sw cache" "a cached build is not the uncached one: $(err c1) $(err c2) $(err c3) $(err c4)"; fi
}
cases --no-moves "$@"
cases --no-borrows "$@"
cases --no-regions "$@"
cases --no-niche "$@"

printf 'no-moves: %s passed, %s failed\n' "$passed" "$failed"
[ "$failed" -eq 0 ]
