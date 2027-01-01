#!/usr/bin/env bash
# An archive's folder, put together from built programs, and its `nazm build --target` with nothing set that says where the
# linker and the kits are (`openspec/changes/cross-build`, D4):
#
#   archive-layout.sh NAZM PIPELINE NZCG CC KITS DIR TARGET...
#
# CC is what scripts/cross-kits/lld.py or scripts/windows-cc/copy.py made, KITS what scripts/cross-kits/make.py made; DIR, which
# is made, is laid out as scripts/release-archive.sh lays out an archive (without `nazm-mcp`) and is kept. No `lld` is on `PATH`.
set -eu
[ $# -ge 7 ] || { sed -n 5p "$0" >&2; exit 5; }
nazm=$1 pipeline=$2 nzcg=$3 cc=$4 kits=$5 dir=$6; shift 6
[ ! -e "$dir" ] || { echo "$dir is there already" >&2; exit 5; }
exe=; case $nazm in *.exe) exe=.exe ;; esac
mkdir -p "$dir/bin" "$dir/libexec/nazm"; dir=$(cd "$dir" && pwd)
cp "$nazm" "$dir/bin/nazm$exe"; cp "$pipeline" "$dir/libexec/nazm/nazm-pipeline$exe"; cp "$nzcg" "$dir/libexec/nazm/nzcg$exe"
cp -R "$cc" "$dir/libexec/nazm/cc"; cp -R "$kits" "$dir/libexec/nazm/kits"
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
printf 'fn main() { println("hi") }\n' > "$work/hi.nz"
unset NAZM_LIBRARY NAZM_PIPELINE NAZM_NZCG NAZM_KITS NAZM_LLD NAZM_LIBEXEC NAZM_CLANG
export NAZM_CACHE_DIR="$work/store" NAZM_USER_CACHE_DIR="$work/user"
path=; IFS=:; for p in $PATH; do [ -e "$p/lld" ] || [ -e "$p/lld.exe" ] || [ -e "$p/ld.lld" ] || path=$path:$p; done; unset IFS
[ -n "$exe" ] || PATH=$path
export PATH="$dir/bin:${PATH#:}"
bad=0
said=$(nazm doctor 2>&1) || true
for t in "$@"; do
    printf '%s\n' "$said" | grep -q "links .*$t.* with .*libexec.nazm.cc.bin.*LLD" || { bad=$((bad + 1)); echo "FAILED doctor does not say $t: $said"; }
    nazm build --target "$t" "$work/hi.nz" --out "$work/hi.$t" > "$work/said" 2>&1 && [ -s "$work/hi.$t" ] || { bad=$((bad + 1)); echo "FAILED $t: $(tail -n 4 "$work/said")"; }
done
echo "archive-layout: $# targets, $bad failed"
[ "$bad" -eq 0 ]
