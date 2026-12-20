#!/bin/bash
# The runtime units a release ships precompiled (`openspec/changes/precompiled-runtime/`, design D5):
# every shared unit of the programs below, built at every optimisation level, plain and `--release`,
# filed under the shipped identity (target and compile arguments, not the machine's compiler) in
# OUT/native/, with OUT/PRECOMPILED.txt naming each entry's digest.
#
#   scripts/precompile-runtime.sh BIN OUT [TRIPLE]
#
# BIN holds the release's `nazm`, `pl` and `cg` (the self-build's last stage, the names
# toolchain/selfbuild/programs.txt gives them); OUT is a new directory; TRIPLE defaults to this
# host's. The builds are Nazm-built programs, so this runs where one may: contained on Linux
# (`cargo xtask contained run 'bash scripts/precompile-runtime.sh ...'`), through `host-run` on
# macOS (toolchain/lib/stage.sh). `nazm build` writes the entries (`NAZM_PRECOMPILE_TO`); the units
# it compiles are the shared ones only (the runtime, the switch, the stack, the allocator, ...: never
# a program's own, never the entry). The programs are the benchmarks' (bench/programs) and the
# tasks program of tests/compat; scripts/release-archive.sh --precompiled OUT ships the result.
set -u
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
stage_name=precompile-runtime
. "$root/toolchain/lib/stage.sh"
[ $# -ge 2 ] && [ $# -le 3 ] || stage_fail "usage: precompile-runtime.sh BIN OUT [TRIPLE]"
bin=$1 out=$2 triple=${3:-}
STAGE_HEAP=${STAGE_HEAP:-2G}
stage_init "$root"
for p in nazm pl cg; do [ -x "$bin/$p" ] || stage_fail "$bin/$p is missing"; done
if [ -e "$out" ] && [ -n "$(ls -A "$out" 2> /dev/null)" ]; then stage_fail "refused [out-exists]: $out is not empty; give a new directory"; fi
mkdir -p "$out" && out=$(CDPATH= cd -- "$out" && pwd)
sha256_of() { if command -v sha256sum > /dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }
unset NAZM_PIPELINE NAZM_NZCG NAZM_LIBRARY NAZM_LIBEXEC NAZM_PRECOMPILED
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
printf 'fn main() {\n    println("precompile")\n}\n' > "$work/hello.nz"
programs=("$work/hello.nz" "$root"/bench/programs/*.nz "$root/tests/compat/v1/run/tasks.nz")
target=()
[ -n "$triple" ] && target=(--target "$triple")
built=0
for opt in 0 1 2 3; do
    for mode in plain release; do
        flags=()
        [ $mode = release ] && flags=(--release)
        # A plain `-O0` build is `nzcg`'s by default (0.13 M2): its runtime units are not the LLVM backend's, so both are
        # built (`--backend llvm` is still what a user asks for to get LLVM at `-O0`). Every other build is LLVM's.
        backends=("")
        [ "$opt" = 0 ] && [ $mode = plain ] && backends=("--backend nazm" "--backend llvm")
        for src in "${programs[@]}"; do
            for backend in "${backends[@]}"; do
                # shellcheck disable=SC2086
                env NAZM_PRECOMPILE_TO="$out" NAZM_USER_CACHE_DIR="$work/user" NAZM_LIBRARY="$root/library" \
                    NAZM_PIPELINE="$bin/pl" NAZM_NZCG="$bin/cg" \
                    "$STAGE_RUN" 900 "$bin/nazm" build --no-cache --opt-level "$opt" $backend ${flags[@]+"${flags[@]}"} ${target[@]+"${target[@]}"} \
                    "$src" -o "$work/prog" > /dev/null 2> "$work/err" < /dev/null \
                    || stage_fail "the build of $src (-O$opt, $mode${backend:+, $backend}) failed: $(tail -c 400 "$work/err")"
                built=$((built + 1))
            done
        done
    done
done
entries=$(cd "$out" && find native -type f -name '*.nzo' | LC_ALL=C sort)
[ -n "$entries" ] || stage_fail "no unit was filed: this nazm does not write NAZM_PRECOMPILE_TO"
{
    echo "schema nazm.precompiled-runtime/1"
    echo "triple ${triple:-host}"
    echo "source-commit ${NAZM_SOURCE_COMMIT:-$(git -C "$root" rev-parse HEAD 2> /dev/null || echo unknown)}"
    echo "build-input-digest $(sh "$root/scripts/source-digest.sh" --root "$root" 2> /dev/null || echo unknown)"
    echo "clang $(clang --version 2> /dev/null | head -1)"
    echo "builds $built"
    echo "entries $(echo "$entries" | wc -l | tr -d ' ')"
    for e in $entries; do echo "sha256 $e $(sha256_of "$out/$e")"; done
} > "$out/PRECOMPILED.txt"
echo "precompile-runtime: $(echo "$entries" | wc -l | tr -d ' ') entries from $built builds in $out"
