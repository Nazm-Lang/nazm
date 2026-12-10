#!/bin/bash
# `nazm build --objects DIR` written in Nazm keeps its scratch directory beside DIR, never in the
# working directory (the Rust seed's twin is `objects_are_built_from_a_working_directory_that_cannot_be_written`
# in crates/nazm-cli/tests/cross.rs). The Nazm `nazm` is built by the checkout's `nazm` with a heap limit of
# at most 2 GiB and run through one `host-run`, from a working directory that cannot be written; the build
# must succeed, write `link.txt`, leave nothing beside the objects, and write nothing in the working directory.
#
#     toolchain/commands/tests/objects-cwd.sh
set -u
stage_name=objects-cwd
. "$(dirname "$0")/../../lib/stage.sh"
stage_init "$(cd "$(dirname "$0")/../../.." && pwd)"
ROOT=$stage_root
NAZM=${NAZM:-$(stage_checkout_nazm "$ROOT")}
OUT=${OBJECTS_CWD_OUT:-${TMPDIR:-/tmp}/nazm-objects-cwd}
rm -rf "$OUT"
mkdir -p "$OUT/bin" "$OUT/ro" "$OUT/dest" || exit 2
OUT=$(cd "$OUT" && pwd -P)
for p in nazm:toolchain/commands/nazm.nz nazm-pipeline:toolchain/pipeline/main.nz nzcg:toolchain/codegen/main.nz; do
    name=${p%%:*}
    stage_build "$NAZM" "$ROOT/${p#*:}" -o "$OUT/bin/$name" > "$OUT/bin/$name.log" 2>&1 || { cat "$OUT/bin/$name.log"; stage_fail "$name did not build"; }
done
cp "$ROOT/tests/compat/v1/run/enums.nz" "$OUT/prog.nz"
chmod 555 "$OUT/ro"
(cd "$OUT/ro" && NAZM_LIBRARY="$ROOT/library" NAZM_PIPELINE="$OUT/bin/nazm-pipeline" NAZM_NZCG="$OUT/bin/nzcg" \
    NAZM_CACHE_DIR="$OUT/store" "$STAGE_RUN" 900 "$OUT/bin/nazm" build --no-cache --target x86_64-pc-windows-gnu \
    --objects "$OUT/dest/o" "$OUT/prog.nz" > "$OUT/build.out" 2> "$OUT/build.err")
status=$?
chmod 755 "$OUT/ro"
fail=0
[ "$status" -eq 0 ] || { echo "objects-cwd: build exited $status"; cat "$OUT/build.err"; fail=1; }
[ -f "$OUT/dest/o/link.txt" ] || { echo "objects-cwd: no link.txt"; fail=1; }
[ "$(ls "$OUT/dest")" = o ] || { echo "objects-cwd: left beside the objects: $(ls "$OUT/dest")"; fail=1; }
[ -z "$(ls -A "$OUT/ro")" ] || { echo "objects-cwd: written in the working directory: $(ls -A "$OUT/ro")"; fail=1; }
[ "$fail" -eq 0 ] && echo "objects-cwd: passed"
exit "$fail"
