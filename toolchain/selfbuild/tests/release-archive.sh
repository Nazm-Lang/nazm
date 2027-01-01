#!/bin/bash
# scripts/release-archive.sh and scripts/verify-selfbuild.sh on a synthetic self-build record (R8 slice 18,
# S18.5). Runs no Nazm-built program: the "stages" are nine copies of one tiny C stub that carries the
# counted-heap message, so the release path's checks (record, digests, fixpoint, image format, ad hoc
# signature, no debug map, counted heap, reproducible archive, verification) are exercised without the host
# rule being touched. aarch64 macOS only (the stub is compiled here); prints `ok` or fails.
set -u
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$here/../../.." && pwd)
[ "$(uname -s)-$(uname -m)" = Darwin-arm64 ] || { echo "skipped: needs an arm64 Mac"; exit 0; }
work=$(mktemp -d) || exit 1
trap 'rm -rf "$work"' EXIT
fail() { echo "FAIL: $*"; exit 1; }
sha() { shasum -a 256 "$1" | cut -d' ' -f1; }

cat > "$work/stub.c" <<'C'
const char *m = "nazm: error[N0406]: out of memory: the heap limit of 2147483648 bytes is reached";
int main(void) { return m[0] == 0; }
C
clang -O0 -o "$work/stub" "$work/stub.c" 2> /dev/null || fail "clang"
codesign -f -s - "$work/stub" 2> /dev/null || fail "codesign"

mkrec() { # DIR: a passed aarch64 record of this tree, stages 1-3 identical
    d=$1; mkdir -p "$d"
    for s in stage1 stage2 stage3; do mkdir -p "$d/$s"; done
    for n in $(grep -v '^[[:space:]]*#' "$root/toolchain/selfbuild/programs.txt" | awk 'NF { print $2 }'); do
        for s in stage1 stage2 stage3; do cp "$work/stub" "$d/$s/$n"; done
    done
    echo "script: host-selfbuild.sh aarch64 (synthetic)" > "$d/environment.txt"
    {
        echo "schema nazm.selfbuild-record/1"; echo "script host-selfbuild.sh"; echo "arch aarch64"
        echo "target aarch64-apple-darwin"; echo "backend llvm"; echo "heap-limit 2G"; echo "stages 3"
        echo "source-commit $(git -C "$root" rev-parse HEAD)"
        if [ -z "$(git -C "$root" status --porcelain)" ]; then echo "source-tree-clean yes"; else echo "source-tree-clean no"; fi
        echo "build-input-digest $(sh "$root/scripts/source-digest.sh" --root "$root")"
        echo "seed-sha256 $(printf seed | shasum -a 256 | cut -d' ' -f1)"
        echo "environment-sha256 $(sha "$d/environment.txt")"
        for f in "$d"/stage?/*; do echo "sha256 $(basename "$(dirname "$f")") $(basename "$f") $(sha "$f")"; done
        echo "summary synthetic"; echo "result passed"
    } > "$d/fixpoint.txt"
}
T=aarch64-apple-darwin
RB="$root/scripts/release-archive.sh --allow-dirty"
RA="$RB --no-cross"
expect_refusal() { # WHY CMD... : the command must exit 2 naming [WHY]
    why=$1; shift
    err=$("$@" 2>&1 > /dev/null); rc=$?
    [ $rc -eq 2 ] && printf '%s' "$err" | grep -q "refused \[$why\]" || fail "expected refusal [$why], got rc=$rc: $err"
}

mkrec "$work/ok"
export SOURCE_DATE_EPOCH=1
bash $RA $T "$work/ok" "$work/out1" > /dev/null || fail "a good record was refused"
bash $RA $T "$work/ok" "$work/out2" > /dev/null || fail "second archive"
cmp -s "$work/out1/nazm-$T.tar.gz" "$work/out2/nazm-$T.tar.gz" || fail "the archive is not reproducible"
grep -q "nazm-$T.tar.gz" "$work/out1/SHA256SUMS" || fail "SHA256SUMS does not list the archive"
(cd "$work/out1" && shasum -a 256 -c SHA256SUMS > /dev/null) || fail "SHA256SUMS does not verify"
grep -q "nazm-$T.tar.gz.intoto.json" "$work/out1/SHA256SUMS" || fail "SHA256SUMS does not list the provenance statement"
python3 -I "$root/scripts/release-provenance.py" check "$work/out1/nazm-$T.tar.gz" "$work/out1/nazm-$T.tar.gz.intoto.json" || fail "the provenance statement is refused"
tar -tzf "$work/out1/nazm-$T.tar.gz" | grep -q "bin/nazm-mcp$" || fail "nazm-mcp is not shipped"
tar -tzf "$work/out1/nazm-$T.tar.gz" | grep -qE "libexec/nazm/(nazm-pipeline|nzcg)$" || fail "stages not shipped"
tar -tzf "$work/out1/nazm-$T.tar.gz" | grep -q "SELFBUILD.txt$" || fail "no SELFBUILD.txt"
if tar -tzf "$work/out1/nazm-$T.tar.gz" | grep -qE "/(fe|check|interp|jtool|mutate)$"; then fail "a harness program is shipped"; fi
bash "$root/scripts/verify-selfbuild.sh" "$work/out1/nazm-$T.tar.gz" > /dev/null || fail "verify-selfbuild refused a good archive"
bash "$root/scripts/verify-selfbuild.sh" "$work/out1/nazm-$T.tar.gz" "$work/ok" > /dev/null || fail "verify-selfbuild against OUT refused a good archive"

# A tampered archive is not verified.
mkdir "$work/un" && tar -C "$work/un" -xzf "$work/out1/nazm-$T.tar.gz"
printf 'x' >> "$work/un/nazm-$T/bin/nazm"
python3 -I "$root/scripts/reproducible-tar.py" "$work/un" "nazm-$T" "$work/bad.tar.gz" 1
bash "$root/scripts/verify-selfbuild.sh" "$work/bad.tar.gz" > /dev/null 2>&1 && fail "verify-selfbuild accepted a changed binary"

# Refusals.
expect_refusal not-a-release-target bash $RA riscv64-unknown-linux-gnu "$work/ok" "$work/o"
expect_refusal no-record bash $RA $T "$work/none" "$work/o"
mkrec "$work/b1"; printf 'x' >> "$work/b1/stage3/nazm"
expect_refusal tampered bash $RA $T "$work/b1" "$work/o"
mkrec "$work/b2"; printf 'x' >> "$work/b2/stage3/nazm"
sed -i '' "s/^sha256 stage3 nazm .*/sha256 stage3 nazm $(sha "$work/b2/stage3/nazm")/" "$work/b2/fixpoint.txt"
expect_refusal not-a-fixpoint bash $RA $T "$work/b2" "$work/o"
mkrec "$work/b3"; sed -i '' 's/^source-commit .*/source-commit 0000000/' "$work/b3/fixpoint.txt"
expect_refusal wrong-commit bash $RA $T "$work/b3" "$work/o"
mkrec "$work/b4"; sed -i '' 's/^heap-limit 2G/heap-limit 1G/' "$work/b4/fixpoint.txt"
expect_refusal wrong-heap-limit bash $RA $T "$work/b4" "$work/o"
mkrec "$work/b5"; sed -i '' '$d' "$work/b5/fixpoint.txt"
expect_refusal not-passed bash $RA $T "$work/b5" "$work/o"
mkrec "$work/b6"; sed -i '' 's/^target .*/target x86_64-apple-darwin/' "$work/b6/fixpoint.txt"
expect_refusal wrong-target bash $RA $T "$work/b6" "$work/o"
# A dirty tree is refused without --allow-dirty (this tree may be clean: then the refusal is not reachable, say so).
if [ -n "$(git -C "$root" status --porcelain)" ]; then expect_refusal dirty bash "$root/scripts/release-archive.sh" --no-cross $T "$work/ok" "$work/o"; fi
# An image with a debug map is refused.
mkrec "$work/b7"; clang -g -O0 -o "$work/stubg" "$work/stub.c" 2> /dev/null && codesign -f -s - "$work/stubg" 2> /dev/null
cp "$work/stubg" "$work/b7/stage3/nazm"; cp "$work/stubg" "$work/b7/stage2/nazm"; cp "$work/stubg" "$work/b7/stage1/nazm"
sed -i '' "s/^\(sha256 stage[123] nazm \).*/\1$(sha "$work/stubg")/" "$work/b7/fixpoint.txt"
expect_refusal not-stripped bash $RA $T "$work/b7" "$work/o"

# The precompiled runtime units (`precompiled-runtime` D5): a synthetic store, shipped, verified, and refused when changed.
mkpre() { # DIR: a store of two entries made for this tree, named as the manifest says
    d=$1; mkdir -p "$d/native/ab" "$d/native/cd"
    printf 'one' > "$d/native/ab/ab1.nzo"; printf 'two' > "$d/native/cd/cd2.nzo"
    {
        echo "schema nazm.precompiled-runtime/1"; echo "triple $T"
        echo "source-commit $(git -C "$root" rev-parse HEAD)"
        echo "build-input-digest $(sh "$root/scripts/source-digest.sh" --root "$root")"
        echo "builds 1"; echo "entries 2"
        echo "sha256 native/ab/ab1.nzo $(sha "$d/native/ab/ab1.nzo")"
        echo "sha256 native/cd/cd2.nzo $(sha "$d/native/cd/cd2.nzo")"
    } > "$d/PRECOMPILED.txt"
}
mkpre "$work/pre"
bash $RA --precompiled "$work/pre" $T "$work/ok" "$work/outp" > /dev/null || fail "a good precompiled store was refused"
bash $RA --precompiled "$work/pre" $T "$work/ok" "$work/outp2" > /dev/null || fail "second archive with units"
cmp -s "$work/outp/nazm-$T.tar.gz" "$work/outp2/nazm-$T.tar.gz" || fail "the archive with units is not reproducible"
tar -tzf "$work/outp/nazm-$T.tar.gz" | grep -q "libexec/nazm/objects/native/ab/ab1.nzo$" || fail "a precompiled unit is not shipped"
bash "$root/scripts/verify-selfbuild.sh" "$work/outp/nazm-$T.tar.gz" > /dev/null || fail "verify-selfbuild refused an archive with units"
mkdir "$work/unp" && tar -C "$work/unp" -xzf "$work/outp/nazm-$T.tar.gz"
printf 'x' >> "$work/unp/nazm-$T/libexec/nazm/objects/native/ab/ab1.nzo"
python3 -I "$root/scripts/reproducible-tar.py" "$work/unp" "nazm-$T" "$work/badp.tar.gz" 1
bash "$root/scripts/verify-selfbuild.sh" "$work/badp.tar.gz" > /dev/null 2>&1 && fail "verify-selfbuild accepted a changed precompiled unit"
mkpre "$work/pre2"; printf 'x' >> "$work/pre2/native/ab/ab1.nzo"
expect_refusal tampered bash $RA --precompiled "$work/pre2" $T "$work/ok" "$work/o"
mkpre "$work/pre3"; sed -i '' 's/^source-commit .*/source-commit 0000000/' "$work/pre3/PRECOMPILED.txt"
expect_refusal wrong-precompiled bash $RA --precompiled "$work/pre3" $T "$work/ok" "$work/o"
mkpre "$work/pre4"; printf 'three' > "$work/pre4/native/ab/extra.nzo"
expect_refusal tampered bash $RA --precompiled "$work/pre4" $T "$work/ok" "$work/o"
expect_refusal no-precompiled bash $RA --precompiled "$work/none" $T "$work/ok" "$work/o"

# The kits and the linker for other systems' programs (`cross-build`): needed unless `--no-cross`, each file checked, shipped
# and verified.
mkkits() { # DIR: a kit of one file for every target
    for t in aarch64-apple-darwin aarch64-unknown-linux-gnu x86_64-apple-darwin x86_64-pc-windows-gnu x86_64-unknown-linux-gnu; do
        mkdir -p "$1/$t"; echo "names of $t" > "$1/$t/names"
        printf 'schema nazm.cross-kit/1\ntarget %s\nfile %s names\n' $t "$(sha "$1/$t/names")" > "$1/$t/kit.txt"
    done
}
mkkits "$work/kits"
expect_refusal no-kits bash $RB $T "$work/ok" "$work/o"
expect_refusal no-cross-lld bash $RB --kits "$work/kits" $T "$work/ok" "$work/o"
expect_refusal usage bash $RA --kits "$work/kits" $T "$work/ok" "$work/o"
expect_refusal wrong-cross-lld bash $RB --kits "$work/kits" --cross-lld "$work/stub" $T "$work/ok" "$work/o"
mkkits "$work/kits2"; echo x >> "$work/kits2/x86_64-unknown-linux-gnu/names"
expect_refusal tampered bash $RB --kits "$work/kits2" --cross-lld "$work/stub" $T "$work/ok" "$work/o"
mkkits "$work/kits3"; rm -r "$work/kits3/x86_64-pc-windows-gnu"
expect_refusal no-kits bash $RB --kits "$work/kits3" --cross-lld "$work/stub" $T "$work/ok" "$work/o"
mkkits "$work/kits4"; echo "file $(sha "$work/stub") ../names" >> "$work/kits4/x86_64-pc-windows-gnu/kit.txt"
expect_refusal bad-kit bash $RB --kits "$work/kits4" --cross-lld "$work/stub" $T "$work/ok" "$work/o"
# NAZM_CROSS_LLD names llvm-mingw's release for this Mac, which is not in this repository.
if [ -n "${NAZM_CROSS_LLD:-}" ]; then
    bash $RB --kits "$work/kits" --cross-lld "$NAZM_CROSS_LLD" $T "$work/ok" "$work/outk" > /dev/null || fail "good kits and a good linker were refused"
    bash "$root/scripts/verify-selfbuild.sh" "$work/outk/nazm-$T.tar.gz" > /dev/null || fail "verify-selfbuild refused an archive with kits"
    grep -q "$(sed -n "s/^$T [^ ]* \([^ ]*\) .*/\1/p" "$root/scripts/cross-kits/LLD.txt")" "$work/outk/nazm-$T.tar.gz.intoto.json" || fail "the provenance does not name the linker's release"
    mkdir "$work/unk" && tar -C "$work/unk" -xzf "$work/outk/nazm-$T.tar.gz"; k="$work/unk/nazm-$T/libexec/nazm"
    [ "$(ls "$k/kits" | tr '\n' ' ')" = "aarch64-unknown-linux-gnu x86_64-apple-darwin x86_64-pc-windows-gnu x86_64-unknown-linux-gnu " ] || fail "the kits shipped are not the four others"
    "$k/cc/bin/lld" -flavor gnu --version | grep -q '^LLD ' || fail "the shipped linker does not run"
    for what in changed added; do
        if [ $what = changed ]; then echo x >> "$k/kits/x86_64-apple-darwin/names"; else echo x > "$k/kits/extra"; fi
        python3 -I "$root/scripts/reproducible-tar.py" "$work/unk" "nazm-$T" "$work/badk.tar.gz" 1
        bash "$root/scripts/verify-selfbuild.sh" "$work/badk.tar.gz" > /dev/null 2>&1 && fail "verify-selfbuild accepted a kit with a file $what"
        echo "names of x86_64-apple-darwin" > "$k/kits/x86_64-apple-darwin/names"
    done
    rm -rf "$work/unk" "$work/badk.tar.gz"
else echo "the archive with kits skipped: NAZM_CROSS_LLD names no llvm-mingw release"; fi

# The Windows archive's own clang and linker (`windows-linker` D3): needed there, for no other target, only the pinned file's.
W=x86_64-pc-windows-gnu
expect_refusal usage bash $RA --windows-cc "$work/stub" $T "$work/ok" "$work/o"
expect_refusal no-windows-cc bash $RA $W "$work/ok" "$work/o"
if ! command -v x86_64-w64-mingw32-gcc > /dev/null; then echo "ok (the Windows archive skipped: no MinGW-w64 gcc here)"; exit 0; fi
x86_64-w64-mingw32-gcc -s -o "$work/stub.exe" "$work/stub.c" || fail "MinGW-w64's gcc"
d="$work/win"; mkdir -p "$d/win" "$d/win2"
for n in $(grep -v '^[[:space:]]*#' "$root/toolchain/selfbuild/programs.txt" | awk 'NF { print $2 }'); do cp "$work/stub.exe" "$d/win/$n.exe"; cp "$work/stub.exe" "$d/win2/$n.exe"; done
echo "script: windows-selfbuild.sh (synthetic)" > "$d/environment.txt"
{
    sed -n '1p' "$work/ok/fixpoint.txt"; echo "script windows-selfbuild.sh"; echo "target $W"
    grep -E '^(backend|heap-limit|source-commit|source-tree-clean|build-input-digest|seed-sha256) ' "$work/ok/fixpoint.txt"
    echo "environment-sha256 $(sha "$d/environment.txt")"; echo "builder $work/ok/stage3/nazm"
    echo "builder-sha256 $(sha "$work/ok/stage3/nazm")"; echo "builder-record-sha256 $(sha "$work/ok/fixpoint.txt")"
    for f in "$d"/win/* "$d"/win2/*; do echo "sha256 $(basename "$(dirname "$f")") $(basename "$f") $(sha "$f")"; done
    echo "result passed"
} > "$d/fixpoint.txt"
expect_refusal wrong-windows-cc bash $RA --windows-cc "$work/stub.exe" $W "$d" "$work/o"
expect_refusal wrong-windows-cc bash $RA --windows-cc "$work/none.zip" $W "$d" "$work/o"
expect_refusal usage bash $RB --windows-cc "$work/stub.exe" --kits "$work/kits" --cross-lld "$work/stub" $W "$d" "$work/o"
# NAZM_WINDOWS_CC names llvm-mingw's release, which is not in this repository.
if [ -z "${NAZM_WINDOWS_CC:-}" ]; then echo "ok (a whole Windows archive skipped: NAZM_WINDOWS_CC names no llvm-mingw release)"; exit 0; fi
cp "$NAZM_WINDOWS_CC" "$work/changed.zip"; printf 'x' >> "$work/changed.zip"
expect_refusal wrong-windows-cc bash $RA --windows-cc "$work/changed.zip" $W "$d" "$work/o"
rm "$work/changed.zip"
bash $RA --windows-cc "$NAZM_WINDOWS_CC" $W "$d" "$work/outw" > /dev/null || fail "a good Windows record was refused"
bash $RA --windows-cc "$NAZM_WINDOWS_CC" $W "$d" "$work/outw2" > /dev/null || fail "second Windows archive"
cmp -s "$work/outw/nazm-$W.tar.gz" "$work/outw2/nazm-$W.tar.gz" || fail "the Windows archive is not reproducible"
bash "$root/scripts/verify-selfbuild.sh" "$work/outw/nazm-$W.tar.gz" "$d" > /dev/null || fail "verify-selfbuild refused the Windows archive"
# Every listed file and the licences, nothing else, and each the release's own bytes.
mkdir "$work/unw" && tar -C "$work/unw" -xzf "$work/outw/nazm-$W.tar.gz"
cc="$work/unw/nazm-$W/libexec/nazm/cc"
{ sed -n 's/^file //p' "$root/scripts/windows-cc/FILES.txt"; echo LICENSES.txt; } | LC_ALL=C sort > "$work/want"
(cd "$cc" && find . -type f | sed 's|^\./||' | LC_ALL=C sort) > "$work/have"
cmp -s "$work/want" "$work/have" || fail "libexec/nazm/cc is not what FILES.txt lists: $(diff "$work/want" "$work/have" | head -5)"
top=$(sed -n 's/^archive \(.*\)\.zip$/\1/p' "$root/scripts/windows-cc/FILES.txt")
for f in bin/clang.exe bin/mingw32-common.cfg x86_64-w64-mingw32/lib/crt2.o; do
    unzip -p "$NAZM_WINDOWS_CC" "$top/$f" | cmp -s - "$cc/$f" || fail "$f is not the release's"
done
# One file changed, and one added.
for what in changed added; do
    if [ $what = changed ]; then printf 'x' >> "$cc/bin/mingw32-common.cfg"; else printf 'x' > "$cc/bin/extra.cfg"; fi
    python3 -I "$root/scripts/reproducible-tar.py" "$work/unw" "nazm-$W" "$work/badw.tar.gz" 1
    bash "$root/scripts/verify-selfbuild.sh" "$work/badw.tar.gz" > /dev/null 2>&1 && fail "verify-selfbuild accepted a file $what in libexec/nazm/cc"
    if [ $what = changed ]; then unzip -p "$NAZM_WINDOWS_CC" "$top/bin/mingw32-common.cfg" > "$cc/bin/mingw32-common.cfg"; fi
done
echo "ok, $(wc -c < "$work/outw/nazm-$W.tar.gz" | tr -d ' ') bytes in the synthetic Windows archive"
