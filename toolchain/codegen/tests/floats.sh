#!/bin/bash
# Floats in floating-point registers (S3), held to the generator's own code: the generator writes
# `tests/programs/floats_live.nz` and the comparison's n-body (`bench/compare/nazm/nbody.nz`), and
# their disassembly must show
#
#   - aarch64: `blur`, a float function with no call, moves no float through a general register
#     (`fmov x, d` / `fmov d, x`) and no float to or from the frame; `across` keeps its floats in
#     callee-saved d8–d15 across its calls (an `stp d9, d8`), and its unwind entry says so;
#   - aarch64: n-body's `advance` reads `b[i].x` from the array itself, not from a 56-byte copy
#     of the element (no unrolled element copy: at most a few `ldr x11, [x10], #8`);
#   - x86-64: `blur` computes in an allocated xmm register (xmm8–xmm12).
#
#     toolchain/codegen/tests/floats.sh
#     NZCG_EXE=PATH toolchain/codegen/tests/floats.sh     (a generator already built: a baseline's,
#                                                         or a mutant's)
#
# Prints one line per check and `N passed, M failed`; exit status 0 only when every check passes.
# Run outputs are not compared here: `tests/run.sh` compares every program of tests/programs/.
set -u
stage_name=codegen-floats
. "$(dirname "$0")/../../lib/stage.sh"
stage_init "$(cd "$(dirname "$0")/../../.." && pwd)"
NAZM=${NAZM:-$(stage_checkout_nazm "$stage_root")}
REF=${NAZM_REF:-$HOME/.cache/nazm-target-track9/debug/nazm}
HERE=$(cd "$(dirname "$0")/.." && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
OUT=${NZCG_OUT:-$HERE/out}/floats
NZCG=${NZCG_EXE:-$OUT/nzcg}
OBJDUMP=${OBJDUMP:-$(xcrun -f llvm-objdump 2>/dev/null || echo /Library/Developer/CommandLineTools/usr/bin/llvm-objdump)}
mkdir -p "$OUT"
if [ -z "${NZCG_EXE:-}" ]; then
  stage_build "$NAZM" "$HERE/main.nz" -o "$NZCG" >"$OUT/build.log" 2>&1 || { cat "$OUT/build.log"; exit 2; }
fi

passed=0; failed=0
check() {
  if [ "$2" = yes ]; then echo "passed  $1"; passed=$((passed+1)); else echo "FAILED  $1"; failed=$((failed+1)); fi
}

# gen TARGET SRC NAME: the generator's objects for SRC, disassembled into $OUT/NAME-TARGET.s.
gen() {
  local W=$OUT/$3-$1
  rm -rf "$W"; mkdir -p "$W"
  "$REF" lir --target "$1" --ops "$2" >"$W/lir.txt" 2>"$W/lir.err" || return 1
  "$STAGE_RUN" 300 "$NZCG" --target "$1" "$W/lir.txt" "$W" >/dev/null 2>"$W/gen.err" || return 1
  "$OBJDUMP" -d --no-show-raw-insn "$W"/unit-*.o >"$W.s" 2>/dev/null
  "$OBJDUMP" --unwind-info "$W"/unit-0.o >"$W.unwind" 2>/dev/null
}

# body FILE FUNCTION: the disassembly of one function.
body() {
  awk -v f="$2" '/^[0-9a-f]+ <.*>:$/ { on = index($0, "." f ">:") > 0 } on' "$1"
}

gen aarch64-apple-darwin "$HERE/tests/programs/floats_live.nz" live || { echo "the generator refused floats_live.nz"; exit 2; }
gen aarch64-apple-darwin "$ROOT/bench/compare/nazm/nbody.nz" nbody || { echo "the generator refused nbody.nz"; exit 2; }
gen x86_64-apple-darwin "$HERE/tests/programs/floats_live.nz" live || { echo "the generator refused floats_live.nz (x86_64)"; exit 2; }

blur=$(body "$OUT/live-aarch64-apple-darwin.s" blur)
n=$(printf '%s\n' "$blur" | grep -cE 'fmov[[:space:]]+(x[0-9]+, d[0-9]+|d[0-9]+, x[0-9]+)')
check "aarch64 blur: no float through a general register ($n fmov)" "$([ -n "$blur" ] && [ "$n" -eq 0 ] && echo yes)"
n=$(printf '%s\n' "$blur" | grep -cE '(ldr|str)[[:space:]]+d[0-9]+, \[sp')
check "aarch64 blur: no float through the frame ($n)" "$([ -n "$blur" ] && [ "$n" -eq 0 ] && echo yes)"

across=$(body "$OUT/live-aarch64-apple-darwin.s" across)
check "aarch64 across: floats kept in d8-d15 across its calls" \
  "$(printf '%s\n' "$across" | grep -qE 'stp[[:space:]]+d9, d8, \[sp, #-(16|0x10)\]!' && echo yes)"
check "aarch64 across: its compact unwind entry saves d8/d9" \
  "$(grep -qiE 'encoding.*0x04000[1-9a-f][0-9a-f][0-9a-f]' "$OUT/live-aarch64-apple-darwin.unwind" && echo yes)"

advance=$(body "$OUT/nbody-aarch64-apple-darwin.s" advance)
n=$(printf '%s\n' "$advance" | grep -cE 'ldr[[:space:]]+x11, \[x10\], #(8|0x8)')
check "aarch64 n-body advance: fields read in place ($n element-copy loads)" "$([ -n "$advance" ] && [ "$n" -le 8 ] && echo yes)"
n=$(printf '%s\n' "$advance" | grep -cE 'f(add|sub|mul|div|sqrt)[[:space:]]+d(8|9|1[0-5]|1[89]|2[0-9]|3[01]),')
check "aarch64 n-body advance: arithmetic into allocated d registers ($n)" "$([ "$n" -ge 20 ] && echo yes)"

blur=$(body "$OUT/live-x86_64-apple-darwin.s" blur)
check "x86_64 blur: arithmetic in an allocated xmm register" \
  "$(printf '%s\n' "$blur" | grep -qE '(add|sub|mul|div|sqrt)sd[[:space:]]+%xmm[0-9]+, %xmm(8|9|1[0-2])$' && echo yes)"

echo "$passed passed, $failed failed"
[ "$failed" -eq 0 ]
