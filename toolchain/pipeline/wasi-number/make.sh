#!/bin/sh
# The C library a WASI program's number runtime calls (`openspec/changes/wasi-numbers/`).
#
#     toolchain/pipeline/wasi-number/make.sh check   cross-check wasi_number.c against this machine's C library
#     toolchain/pipeline/wasi-number/make.sh write   check, then write its LLVM text into rtext.nz
#
# `wasi_number.c` is the reference source of `rt_wasi_NUMBER_LIBC` (`snprintf` for `%.*f`, `%.*e` and
# `%lld`, `strtod`, `strtof`, `atoll`, with no library beneath them: design D5 of `wasm-toolchain`).
# `check.c` compares it with the host C library over random and chosen doubles, floats and strings; the
# check must report `bad 0`. `write` compiles the same source for wasm32 with `$CLANG` (any clang with
# the WebAssembly target; Apple's has it), cleans the text of what only a newer LLVM reads (`clean.py`)
# and replaces the body of `rt_wasi_NUMBER_LIBC` in `rtext.nz` (a function `runtime_text.py`'s `OWN`
# names, so the file is the toolchain's own). The text in `rtext.nz` is what ships; the C is how it was
# made and what it is checked against.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../../.." && pwd)
mode=${1:-check}
CLANG=${CLANG:-clang}
N=${N:-200000}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/wasi-number.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

$CLANG -O2 -Wall -Wno-unused -Dsnprintf=nz_snprintf -Dstrtod=nz_strtod -Dstrtof=nz_strtof -Datoll=nz_atoll \
    -c "$here/wasi_number.c" -o "$tmp/number.o"
$CLANG -O2 "$here/check.c" "$tmp/number.o" -lm -o "$tmp/check"
"$tmp/check" "$N"
[ "$mode" = write ] || exit 0

$CLANG --target=wasm32-unknown-wasip1 -Os -ffreestanding -fno-builtin -fno-discard-value-names -S -emit-llvm \
    "$here/wasi_number.c" -o "$tmp/number.ll"
python3 -I "$here/clean.py" "$tmp/number.ll" "$tmp/number.clean.ll"
python3 -I - "$root/toolchain/pipeline/rtext.nz" "$tmp/number.clean.ll" <<'PY'
import sys
path, ll = sys.argv[1], sys.argv[2]
text = open(path).read()
head = "pub fn rt_wasi_NUMBER_LIBC() -> Str ! {} {\n    r#\"\n"
a = text.index(head) + len(head)
b = text.index("\"#\n}\n", a)
body = open(ll).read()
assert '"#' not in body
new = "declare double @llvm.fabs.f64(double)\n\n" + body
open(path, "w").write(text[:a] + new + text[b:])
PY
echo "wasi-number: rt_wasi_NUMBER_LIBC written; run toolchain/pipeline/tests/runtime_text.py --check"
