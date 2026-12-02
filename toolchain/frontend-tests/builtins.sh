#!/bin/sh
# Holds `compiler/builtins.nz`'s seed rows to `nazm_sema::Intrinsic`, through the reference dumper's
# `builtins` mode (`openspec/changes/r2-front-end/design.md`, D14).
#
#     toolchain/frontend-tests/builtins.sh --check
#
# Until the seed's freeze this script wrote the whole file. Since `supervision` (0.12.0) the file is
# the source: the toolchain adds built-ins of its own (`bi_own_rows`) and its checker identity
# (`bi_identity`) is its own, so only `bi_seed_rows` is compared — row for row with the dumper's
# `bi_rows`, which is the frozen seed's table (as `runtime_text.py --check` holds `rtext.nz`).
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
ref_target=${R2_REF_TARGET:-"$HOME/.cache/nazm-target-r2"}
[ "${1:-}" = "--check" ] || { echo "builtins.sh: compiler/builtins.nz is the source since supervision; only --check remains" >&2; exit 2; }
(cd "$root/toolchain/frontend-tests/refdump" && CARGO_TARGET_DIR="$ref_target" cargo build --release --quiet)
# `rows FN FILE`: the `strs_push` lines of function FN in FILE.
rows() { awk -v fn="$1" '$0 ~ "^(pub )?fn " fn "\\(" { on = 1; next } on && /^}/ { on = 0 } on && /strs_push/' "$2"; }
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
"$ref_target/release/nazm-r2-refdump" builtins > "$tmp/ref.nz"
rows bi_rows "$tmp/ref.nz" > "$tmp/want"
rows bi_seed_rows "$root/compiler/builtins.nz" > "$tmp/got"
[ -s "$tmp/want" ] || { echo "builtins.sh: the dumper wrote no rows" >&2; exit 1; }
cmp -s "$tmp/want" "$tmp/got" \
  || { echo "builtins.sh: compiler/builtins.nz's seed rows differ from nazm_sema::Intrinsic:" >&2; diff "$tmp/want" "$tmp/got" | head -20 >&2; exit 1; }
echo "builtins.sh: $(wc -l < "$tmp/got" | tr -d ' ') seed rows agree"
