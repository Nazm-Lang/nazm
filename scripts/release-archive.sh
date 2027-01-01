#!/bin/bash
# The release archive of a cut-over target, from the Nazm-built binaries (R8 slice 18, the cut-over;
# `openspec/changes/r8-cut-over/design.md`, S18.1-S18.5).
#
#   scripts/release-archive.sh [--allow-dirty] [--builder-record DIR] [--precompiled DIR] [--windows-cc ZIP]
#       [--kits DIR [--cross-lld TARBALL] | --no-cross] TRIPLE RECORD_DIR OUTDIR
#
# TRIPLE is one of the three targets 0.11.0 shipped, aarch64-apple-darwin, x86_64-apple-darwin,
# x86_64-pc-windows-gnu, or one of the two Linux ones (linux-toolchain L4), aarch64-unknown-linux-gnu,
# x86_64-unknown-linux-gnu. RECORD_DIR is the OUT of a passed self-build of this checkout's commit:
#
#   - macOS: `toolchain/selfbuild/host-selfbuild.sh aarch64|x86_64 OUT` (seed -> stage 1 -> 2 -> 3,
#     every Nazm-built step one `host-run`); what ships is its stage 3, which equals stage 2;
#   - Windows: `toolchain/selfbuild/windows-selfbuild.sh HOST OUT`, whose builder is the stage 3 of a
#     passed macOS self-build of the same commit; what ships is its first build, which equals its second;
#   - aarch64 Linux: the record `cargo xtask contained linux-selfbuild` exports
#     (toolchain/selfbuild/linux-selfbuild.sh, seed -> stage 1 -> 2 -> 3 in the contained runner's
#     aarch64 Linux), unpacked; what ships is its stage 3, which equals stage 2;
#   - x86_64 Linux: the record `linux-x86-build` then `--platform amd64 linux-x86-run` export
#     (toolchain/selfbuild/linux-x86-selfbuild.sh), unpacked: the nine cross-built twice by the stage 3
#     of a passed aarch64 Linux self-build of the same commit, then run under amd64 emulation; what ships
#     is its first build, which equals its second. --builder-record DIR names that aarch64 record
#     (unpacked), which the x86_64 record names by digest only; it is checked as the Windows path checks
#     its macOS builder.
#
# The Linux archives are made here, on the macOS host, as the others are: the records are exported to
# it, and every archive of a release lands in one OUTDIR under one SHA256SUMS, through the same
# scripts/reproducible-tar.py. Their images are checked by scripts/elf-image.py, which reads the ELF
# headers itself (this host has no readelf): the macOS and Windows paths are unchanged.
#
# --precompiled DIR ships the runtime units scripts/precompile-runtime.sh made (`precompiled-runtime` D5) as
# libexec/nazm/objects/: DIR/PRECOMPILED.txt must be a nazm.precompiled-runtime/1 for this TRIPLE, commit and
# build-input digest, and every entry in it the file's digest on disk. Without it the archive has none and
# `nazm build` compiles the shared units as before.
#
# --windows-cc ZIP, needed for x86_64-pc-windows-gnu and for no other, is llvm-mingw's release, a file the releaser
# downloaded: the driver and linker `nazm build` uses there are copied from it to libexec/nazm/cc/
# (`windows-linker` D3). scripts/windows-cc/FILES.txt pins its SHA-256 and lists every file copied.
#
# --kits DIR is what scripts/cross-kits/make.py made with --windows: the files `nazm build --target` links another
# system's program with, shipped as libexec/nazm/kits/ but for TRIPLE's own. --cross-lld TARBALL, for every TRIPLE but
# Windows (whose --windows-cc holds one), is llvm-mingw's release for that system: the linker for those programs is
# copied from it to libexec/nazm/cc/ (`cross-build` D4; scripts/cross-kits/LLD.txt pins it). An archive without them
# needs --no-cross, so that none is made so by mistake.
#
# The Rust seed is never packaged here: it is stage 0, and it is named in the record by its digest only.
# Nothing here runs a Nazm-built program (the version is read from the source), and nothing is uploaded,
# tagged or signed: signing is the copyright holder's step (scripts/sign-release.sh), after the gates.
#
# Writes OUTDIR/nazm-TRIPLE.tar.gz (scripts/reproducible-tar.py: the same bytes for the same inputs) and
# OUTDIR/nazm-TRIPLE.tar.gz.intoto.json (scripts/release-provenance.py), and
# rewrites OUTDIR/SHA256SUMS over every archive and statement there. Refuses, naming why, unless the record says
# `result passed`, names this commit and this tree's build-input digest, every digest in it is the file's
# on disk, the stages agree byte for byte, and each shipped image is what the target needs (format,
# architecture, the counted heap at 2 GiB, on macOS an ad hoc signature that verifies and no debug map, and
# on Linux a PIE, stripped, bound now with GNU_RELRO and a stack that is not executable).
# --allow-dirty lets a tree with uncommitted changes through and says so in SELFBUILD.txt: never for a release.
set -euo pipefail

say() { printf 'release-archive: %s\n' "$*"; }
refuse() { printf 'release-archive: refused [%s]: %s\n' "$1" "$2" >&2; exit 2; }

allow_dirty=no builder_rec= precompiled= windows_cc= kits= cross_lld= no_cross=
while [ $# -gt 0 ]; do
    case $1 in
        --allow-dirty) allow_dirty=yes; shift ;;
        --precompiled) [ $# -ge 2 ] || refuse usage "--precompiled needs a directory"; precompiled=$2; shift 2 ;;
        --windows-cc) [ $# -ge 2 ] || refuse usage "--windows-cc needs a file"; windows_cc=$2; shift 2 ;;
        --kits) [ $# -ge 2 ] || refuse usage "--kits needs a directory"; kits=$2; shift 2 ;;
        --cross-lld) [ $# -ge 2 ] || refuse usage "--cross-lld needs a file"; cross_lld=$2; shift 2 ;;
        --no-cross) no_cross=yes; shift ;;
        --builder-record) [ $# -ge 2 ] || refuse usage "--builder-record needs a directory"; builder_rec=$2; shift 2 ;;
        *) break ;;
    esac
done
[ $# -eq 3 ] || { printf 'usage: %s [--allow-dirty] [--builder-record DIR] [--precompiled DIR] [--windows-cc ZIP] [--kits DIR [--cross-lld TARBALL] | --no-cross] TRIPLE RECORD_DIR OUTDIR\n' "$0" >&2; exit 2; }
triple=$1 rec_dir=$2 outdir=$3
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)

[ "$(uname -s)" = Darwin ] || refuse not-macos "the release archives are made on the macOS host the self-builds ran on or exported to (the signature is verified with codesign)"
case $triple in
    aarch64-apple-darwin) kind=macos arch=aarch64 file_arch=arm64 exe= ;;
    x86_64-apple-darwin) kind=macos arch=x86_64 file_arch=x86_64 exe= ;;
    x86_64-pc-windows-gnu) kind=windows arch=x86_64 file_arch= exe=.exe ;;
    aarch64-unknown-linux-gnu) kind=linux arch=aarch64 file_arch= exe= ;;
    x86_64-unknown-linux-gnu) kind=linux-x86 arch=x86_64 file_arch= exe= ;;
    *) refuse not-a-release-target "$triple is not one of the release targets (aarch64-apple-darwin, x86_64-apple-darwin, x86_64-pc-windows-gnu, aarch64-unknown-linux-gnu, x86_64-unknown-linux-gnu); the seed's archive of other targets is scripts/host-archive.sh, internal only" ;;
esac
if [ $kind = linux-x86 ]; then
    [ -n "$builder_rec" ] || refuse no-builder-record "$triple is cross-built: name the aarch64 Linux record that built it with --builder-record DIR"
elif [ -n "$builder_rec" ]; then
    refuse usage "--builder-record is for x86_64-unknown-linux-gnu, whose builder is an aarch64 Linux stage 3"
fi
if [ $kind = windows ]; then
    [ -n "$windows_cc" ] || refuse no-windows-cc "$triple carries its own clang and linker: name llvm-mingw's release with --windows-cc ZIP (scripts/windows-cc/FILES.txt says which)"
elif [ -n "$windows_cc" ]; then
    refuse usage "--windows-cc is for x86_64-pc-windows-gnu only"
fi
if [ -n "$no_cross" ]; then
    [ -z "$kits$cross_lld" ] || refuse usage "--no-cross leaves out what --kits and --cross-lld name"
elif [ -z "$kits" ]; then
    refuse no-kits "name the kits for other systems' programs with --kits DIR (scripts/cross-kits/make.py makes them), or leave them out with --no-cross"
elif [ $kind = windows ]; then
    [ -z "$cross_lld" ] || refuse usage "--cross-lld is not for x86_64-pc-windows-gnu, whose --windows-cc holds a linker"
elif [ -z "$cross_lld" ]; then
    refuse no-cross-lld "name llvm-mingw's release for $triple with --cross-lld TARBALL (scripts/cross-kits/LLD.txt says which)"
fi
[ -d "$rec_dir" ] || refuse no-record "$rec_dir is not a directory"
rec_dir=$(CDPATH= cd -- "$rec_dir" && pwd)
rec="$rec_dir/fixpoint.txt"
[ -f "$rec" ] || refuse no-record "$rec is missing: only a self-build that passed writes it"

sha256_of() { shasum -a 256 "$1" | cut -d' ' -f1; }
field() { sed -n "s/^$1 //p" "$2" | head -1; }

# --- the record -------------------------------------------------------------------------------------
[ "$(head -1 "$rec")" = "schema nazm.selfbuild-record/1" ] || refuse bad-record "$rec is not a nazm.selfbuild-record/1"
[ "$(tail -1 "$rec")" = "result passed" ] || refuse not-passed "$rec does not end with 'result passed'"
case $kind in
    macos) want_script=host-selfbuild.sh ;;
    windows) want_script=windows-selfbuild.sh ;;
    linux) want_script=linux-selfbuild.sh ;;
    linux-x86) want_script=linux-x86-selfbuild.sh ;;
esac
[ "$(field script "$rec")" = "$want_script" ] || refuse wrong-record "$rec is $(field script "$rec")'s, not $want_script's"
[ "$(field target "$rec")" = "$triple" ] || refuse wrong-target "$rec is for $(field target "$rec"), not $triple"
[ "$(field backend "$rec")" = llvm ] || refuse wrong-backend "$rec was built on the $(field backend "$rec") backend; the released one is llvm"
[ "$(field heap-limit "$rec")" = 2G ] || refuse wrong-heap-limit "$rec was built with heap limit $(field heap-limit "$rec"), not the released 2G"
if [ $kind = macos ] || [ $kind = linux ]; then [ "$(field stages "$rec")" = 3 ] || refuse wrong-stages "$rec ran $(field stages "$rec") stages, not 3"; fi

commit=$(git -C "$root" rev-parse HEAD)
[ "$(field source-commit "$rec")" = "$commit" ] || refuse wrong-commit "$rec was built from $(field source-commit "$rec"); this checkout is $commit"
digest=$(sh "$root/scripts/source-digest.sh" --root "$root")
[ "$(field build-input-digest "$rec")" = "$digest" ] || refuse wrong-digest "the build-input digest in $rec is not this tree's ($digest)"
clean=yes
[ -z "$(git -C "$root" status --porcelain)" ] || clean=no
if [ "$clean" = no ] || [ "$(field source-tree-clean "$rec")" != yes ]; then
    [ "$allow_dirty" = yes ] || refuse dirty "the tree (now: clean=$clean; at the build: $(field source-tree-clean "$rec")) has uncommitted changes; commit, rebuild, or --allow-dirty for a dry run"
    clean="no (--allow-dirty)"
fi
[ "$(field environment-sha256 "$rec")" = "$(sha256_of "$rec_dir/environment.txt")" ] || refuse tampered "$rec_dir/environment.txt is not the file the record names"

# Every digest in the record is the file's on disk now.
while read -r _ where name want; do
    f="$rec_dir/$where/$name"
    [ -f "$f" ] || refuse tampered "$rec names $where/$name, which is missing"
    [ "$(sha256_of "$f")" = "$want" ] || refuse tampered "$where/$name is not the file the record names"
done < <(grep '^sha256 ' "$rec")

programs=$(grep -v '^[[:space:]]*#' "$root/toolchain/selfbuild/programs.txt" | grep -v '^[[:space:]]*$' | awk '{ print $2 }')
recsha() { awk -v w="$1" -v n="$2" '$1 == "sha256" && $2 == w && $3 == n { print $4 }' "$rec"; }

if [ $kind = macos ] || [ $kind = linux ]; then
    from=stage3
    for n in $programs; do
        for s in 1 2 3; do [ -n "$(recsha stage$s "$n")" ] || refuse incomplete "$rec has no stage$s $n"; done
        cmp -s "$rec_dir/stage1/$n" "$rec_dir/stage2/$n" && cmp -s "$rec_dir/stage2/$n" "$rec_dir/stage3/$n" \
            || refuse not-a-fixpoint "$n: stages 1, 2 and 3 are not the same bytes"
    done
    builder_lines=
elif [ $kind = windows ]; then
    from=win
    for n in $programs; do
        [ -n "$(recsha win "$n.exe")" ] && [ -n "$(recsha win2 "$n.exe")" ] || refuse incomplete "$rec has no win/win2 $n.exe"
        cmp -s "$rec_dir/win/$n.exe" "$rec_dir/win2/$n.exe" || refuse not-reproducible "$n.exe: the two Windows builds are not the same bytes"
    done
    # The builder is a macOS stage 3 of a passed self-build of the same commit.
    builder=$(field builder "$rec")
    brec="$(dirname -- "$(dirname -- "$builder")")/fixpoint.txt"
    [ -f "$brec" ] || refuse no-builder-record "the builder's record $brec is missing"
    [ "$(sha256_of "$brec")" = "$(field builder-record-sha256 "$rec")" ] || refuse tampered "$brec is not the builder record $rec names"
    [ "$(tail -1 "$brec")" = "result passed" ] && [ "$(field script "$brec")" = host-selfbuild.sh ] && [ "$(field backend "$brec")" = llvm ] \
        || refuse builder-not-passed "$brec is not a passed llvm host-selfbuild record"
    [ "$(field source-commit "$brec")" = "$commit" ] && [ "$(field build-input-digest "$brec")" = "$digest" ] \
        || refuse builder-wrong-commit "the builder was self-built from another tree than this one"
    bsha=$(awk '$1 == "sha256" && $2 == "stage3" && $3 == "nazm" { print $4 }' "$brec")
    [ -n "$bsha" ] && [ "$bsha" = "$(field builder-sha256 "$rec")" ] && [ -f "$builder" ] && [ "$(sha256_of "$builder")" = "$bsha" ] \
        || refuse builder-not-stage3 "the builder $builder is not the stage 3 nazm its record names"
    b2=$(awk '$1 == "sha256" && $2 == "stage2" && $3 == "nazm" { print $4 }' "$brec")
    [ "$b2" = "$bsha" ] || refuse builder-not-a-fixpoint "the builder's stage 2 and stage 3 nazm differ in its record"
    builder_lines=$(sed 's/^/  /' "$brec")
fi
if [ $kind = linux-x86 ]; then
    from=x86
    for n in $programs; do
        [ -n "$(recsha x86 "$n")" ] && [ -n "$(recsha x86b "$n")" ] || refuse incomplete "$rec has no x86/x86b $n"
        cmp -s "$rec_dir/x86/$n" "$rec_dir/x86b/$n" || refuse not-reproducible "$n: the two x86_64 builds are not the same bytes"
    done
    emulation=$(field emulation "$rec")
    [ -n "$emulation" ] || refuse no-emulation "$rec does not say how the x86_64 programs ran (the emulation)"
    # The builder is the aarch64 Linux stage 3 of a passed self-build of the same commit, named by digest.
    [ -d "$builder_rec" ] || refuse no-builder-record "$builder_rec is not a directory"
    builder_rec=$(CDPATH= cd -- "$builder_rec" && pwd)
    brec="$builder_rec/fixpoint.txt"
    [ -f "$brec" ] || refuse no-builder-record "the builder's record $brec is missing"
    [ "$(sha256_of "$brec")" = "$(field builder-record-sha256 "$rec")" ] || refuse tampered "$brec is not the builder record $rec names"
    [ "$(head -1 "$brec")" = "schema nazm.selfbuild-record/1" ] && [ "$(tail -1 "$brec")" = "result passed" ] \
        && [ "$(field script "$brec")" = linux-selfbuild.sh ] && [ "$(field target "$brec")" = aarch64-unknown-linux-gnu ] \
        && [ "$(field backend "$brec")" = llvm ] && [ "$(field heap-limit "$brec")" = 2G ] && [ "$(field stages "$brec")" = 3 ] \
        || refuse builder-not-passed "$brec is not a passed llvm aarch64 linux-selfbuild.sh record at 2G"
    [ "$(field source-commit "$brec")" = "$commit" ] && [ "$(field build-input-digest "$brec")" = "$digest" ] \
        && [ "$(field builder-record-commit "$rec")" = "$commit" ] \
        || refuse builder-wrong-commit "the builder was self-built from another tree than this one"
    bsha=$(awk '$1 == "sha256" && $2 == "stage3" && $3 == "nazm" { print $4 }' "$brec")
    [ -n "$bsha" ] && [ "$bsha" = "$(field builder-sha256 "$rec")" ] && [ -f "$builder_rec/stage3/nazm" ] \
        && [ "$(sha256_of "$builder_rec/stage3/nazm")" = "$bsha" ] \
        || refuse builder-not-stage3 "the builder is not the stage 3 nazm of $brec"
    b2=$(awk '$1 == "sha256" && $2 == "stage2" && $3 == "nazm" { print $4 }' "$brec")
    [ "$b2" = "$bsha" ] || refuse builder-not-a-fixpoint "the builder's stage 2 and stage 3 nazm differ in its record"
    builder_lines=$(sed 's/^/  /' "$brec")
fi

# --- what ships, and the checks of each image ---------------------------------------------------------
# PATH-IN-ARCHIVE  PROGRAM (programs.txt's name). The other five of the nine are built and compared by the
# self-build but are the harness's and the front end's own programs, not the released toolchain.
shipped="bin/nazm$exe nazm
bin/nazm-mcp$exe mcp
libexec/nazm/nazm-pipeline$exe pl
libexec/nazm/nzcg$exe cg"
limit_of() {
    LC_ALL=C grep -ao 'nazm: error\[N0406\]: out of memory: the heap limit of [0-9][0-9]* bytes is reached' "$1" 2> /dev/null \
        | sed 's/.*limit of \([0-9]*\) bytes.*/\1/' | sort -u | tr '\n' ' ' | sed 's/ $//'
}
check_image() { # FILE NAME
    f=$1 n=$2
    desc=$(file -b "$f")
    if [ $kind = macos ]; then
        [ "$desc" = "Mach-O 64-bit executable $file_arch" ] || refuse wrong-image "$n is '$desc', not a Mach-O 64-bit $file_arch executable"
        codesign --verify --strict "$f" 2> /dev/null || refuse unsigned "$n: its signature does not verify (codesign --verify --strict)"
        sigdesc=$(codesign -dv "$f" 2>&1 || true)
        printf '%s\n' "$sigdesc" | grep -q '^Signature=adhoc$' || refuse not-adhoc "$n is not ad hoc signed, as a release build is"
        # A release build is stripped and carries no debug map (S16.3): no SO/OSO/FUN stab is left
        # (ld's own `OPT radr://5614542` marker stays in every image, and says nothing of debug information).
        [ "$(nm -a "$f" 2> /dev/null | grep -cE ' - [0-9a-f]+ [0-9a-f]+ +(SO|OSO|SOL|FUN|BNSYM|ENSYM|GSYM|STSYM) ' || true)" = 0 ] \
            || refuse not-stripped "$n carries a debug map (stab entries); the release build strips it"
    elif [ $kind = windows ]; then
        case $desc in "PE32+ executable (console) x86-64"*) ;; *) refuse wrong-image "$n is '$desc', not a PE32+ x86-64 console executable" ;; esac
    else
        # A Linux release build (linux-toolchain L1): an ELF64 of the architecture, a PIE, stripped, full
        # RELRO and a stack that is not executable, by the headers (scripts/elf-image.py).
        why=$(python3 -I "$root/scripts/elf-image.py" "$f" "$arch") || refuse wrong-image "$n ('$desc'): $why"
    fi
    [ "$(limit_of "$f")" = 2147483648 ] || refuse no-counted-heap "$n does not carry the counted heap at exactly 2 GiB ('$(limit_of "$f")')"
}

version=$(sed -n 's/^fn version() -> Str { "\(.*\)" }$/\1/p' "$root/toolchain/commands/nazm.nz")
[ -n "$version" ] || refuse no-version "the version is not readable from toolchain/commands/nazm.nz"
SOURCE_DATE_EPOCH=${SOURCE_DATE_EPOCH:-$(git -C "$root" log -1 --format=%ct)}

mkdir -p "$outdir"
outdir=$(CDPATH= cd -- "$outdir" && pwd)
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
top="nazm-$triple"
dir="$stage/$top"
mkdir -p "$dir/bin" "$dir/libexec/nazm" "$dir/docs/user"
lines=
while read -r path n; do
    src="$rec_dir/$from/$n$exe"
    check_image "$src" "$n"
    cp "$src" "$dir/$path"
    chmod 0755 "$dir/$path"
    lines="${lines}shipped $path $from $n$exe $(sha256_of "$dir/$path")
"
done <<< "$shipped"
# The precompiled runtime units (`precompiled-runtime` D5), checked against their manifest before they are copied.
if [ -n "$precompiled" ]; then
    pm="$precompiled/PRECOMPILED.txt"
    [ -f "$pm" ] || refuse no-precompiled "$pm is missing: scripts/precompile-runtime.sh writes it"
    [ "$(head -1 "$pm")" = "schema nazm.precompiled-runtime/1" ] || refuse bad-precompiled "$pm is not a nazm.precompiled-runtime/1"
    [ "$(field source-commit "$pm")" = "$commit" ] || refuse wrong-precompiled "$pm was made from $(field source-commit "$pm"); this checkout is $commit"
    [ "$(field build-input-digest "$pm")" = "$digest" ] || refuse wrong-precompiled "the build-input digest in $pm is not this tree's"
    want_triple=${triple}
    [ "$(field triple "$pm")" = "$want_triple" ] || refuse wrong-precompiled "$pm is for $(field triple "$pm"), not $triple"
    n=0
    while read -r _ rel want; do
        [ -f "$precompiled/$rel" ] || refuse tampered "$pm names $rel, which is missing"
        [ "$(sha256_of "$precompiled/$rel")" = "$want" ] || refuse tampered "$rel is not the file $pm names"
        n=$((n + 1))
    done < <(grep '^sha256 ' "$pm")
    [ "$n" -gt 0 ] && [ "$n" = "$(field entries "$pm")" ] || refuse bad-precompiled "$pm lists $n entries, not the $(field entries "$pm") it says"
    [ "$(find "$precompiled/native" -type f | wc -l | tr -d ' ')" = "$n" ] || refuse tampered "$precompiled/native holds files $pm does not list"
fi

cp "$root/README.md" "$root"/LICENSE* "$root/NOTICE" "$root/THIRD-PARTY-NOTICES.md" "$dir/"
cp "$root/docs/user/getting-started.md" "$root/docs/user/support.md" "$dir/docs/user/"
if [ -n "$precompiled" ]; then
    mkdir -p "$dir/libexec/nazm/objects"
    cp -R "$precompiled/native" "$dir/libexec/nazm/objects/native"
    cp "$pm" "$dir/libexec/nazm/objects/PRECOMPILED.txt"
    find "$dir/libexec/nazm/objects" -type f -exec chmod 0644 {} +
    while read -r _ rel want; do
        lines="${lines}precompiled libexec/nazm/objects/$rel $want
"
    done < <(grep '^sha256 ' "$pm")
fi

if [ -n "$windows_cc" ]; then
    said=$(python3 -I "$root/scripts/windows-cc/copy.py" "$windows_cc" "$dir/libexec/nazm/cc" 2>&1) || refuse wrong-windows-cc "$said"
    while IFS= read -r f; do
        rel=${f#"$dir/"}
        lines="${lines}bundled $rel $(sha256_of "$f")
"
    done < <(find "$dir/libexec/nazm/cc" -type f | LC_ALL=C sort)
fi

# What `nazm build --target` needs for other systems (`cross-build`): the kits, each file checked against its `kit.txt`,
# and the linker.
if [ -n "$kits" ]; then
    for t in aarch64-apple-darwin aarch64-unknown-linux-gnu x86_64-apple-darwin x86_64-pc-windows-gnu x86_64-unknown-linux-gnu; do
        list="$kits/$t/kit.txt"
        [ -f "$list" ] || refuse no-kits "$list is missing: scripts/cross-kits/make.py writes it (with --windows, the Windows one)"
        [ "$(head -2 "$list")" = "schema nazm.cross-kit/1
target $t" ] || refuse bad-kit "$list is not the nazm.cross-kit/1 of $t"
        [ "$t" != "$triple" ] || continue
        mkdir -p "$dir/libexec/nazm/kits/$t"
        cp "$list" "$dir/libexec/nazm/kits/$t/kit.txt"
        n=0
        while read -r _ want f; do
            case $f in */* | .* | '') refuse bad-kit "$list names the file '$f'" ;; esac
            [ -f "$kits/$t/$f" ] || refuse tampered "$list names $f, which is missing"
            cp "$kits/$t/$f" "$dir/libexec/nazm/kits/$t/$f"
            [ "$(sha256_of "$dir/libexec/nazm/kits/$t/$f")" = "$want" ] || refuse tampered "$t/$f is not the file $list names"
            n=$((n + 1))
        done < <(grep '^file ' "$list" || true)
        [ "$n" -gt 0 ] || refuse bad-kit "$list names no file"
    done
    find "$dir/libexec/nazm/kits" -type f -exec chmod 0644 {} +
    while IFS= read -r f; do
        lines="${lines}kit ${f#"$dir/"} $(sha256_of "$f")
"
    done < <(find "$dir/libexec/nazm/kits" -type f | LC_ALL=C sort)
fi
if [ -n "$cross_lld" ]; then
    said=$(python3 -I "$root/scripts/cross-kits/lld.py" "$triple" "$cross_lld" "$dir/libexec/nazm/cc" 2>&1) || refuse wrong-cross-lld "$said"
    while IFS= read -r f; do
        lines="${lines}bundled ${f#"$dir/"} $(sha256_of "$f")
"
    done < <(find "$dir/libexec/nazm/cc" -type f | LC_ALL=C sort)
fi

if [ $kind = macos ]; then
    install_text="Unpack anywhere and put bin/ on PATH: \`nazm\` finds its stages, libexec/nazm/, beside the bin/
that PATH names (or set NAZM_LIBEXEC to that directory). The standard library and the runtime are inside
bin/nazm. The binaries are ad hoc signed and not notarized: clear the quarantine once
(xattr -dr com.apple.quarantine nazm-$triple).

\`nazm run --interpret\`, \`nazm check\`, \`nazm fmt\` and the language service need nothing more.
\`nazm build\` writes native code through clang, which must be on PATH (the Xcode Command Line Tools:
xcode-select --install). Rust is never needed.

\`nazm build --backend nazm\` (EXPERIMENTAL) compiles with Nazm's own code generator,
libexec/nazm/nzcg, which must stay where it is beside bin/."
elif [ $kind = windows ]; then
    install_text="Unpack anywhere (Windows' own tar.exe reads this archive: tar -xf nazm-$triple.tar.gz) and put
bin\\ on PATH: \`nazm.exe\` finds its stages, libexec\\nazm\\, beside the bin\\ that PATH names (or set
NAZM_LIBEXEC to that directory). The standard library and the runtime are inside bin\\nazm.exe.

Nothing else is needed: \`nazm build\` writes native code with the clang and the linker in
libexec\\nazm\\cc, which come from llvm-mingw and have their own licences
(libexec\\nazm\\cc\\LICENSES.txt). Nothing of them is on PATH, and a clang that is on PATH is not
used; NAZM_CLANG, an absolute path, names another. \`nazm doctor\` says which one it is. Rust is
never needed. TLS uses Windows' own engine, SChannel.

These executables are not hardened and not signed (docs/user/support.md)."
else
    # The newest C library symbol version the shipped images ask for: the oldest glibc that runs them.
    glibc=$(cat "$rec_dir/$from"/nazm "$rec_dir/$from"/mcp "$rec_dir/$from"/pl "$rec_dir/$from"/cg \
        | LC_ALL=C grep -aoE 'GLIBC_2\.[0-9]+' | sed 's/GLIBC_//' | sort -t. -k2,2n -u | tail -1)
    [ -n "$glibc" ] || refuse no-glibc "the shipped images name no glibc symbol version"
    if [ $kind = linux-x86 ]; then
        provenance="They were cross-built on aarch64 Linux and tested on x86_64 under emulation
($(printf '%s' "$emulation" | cut -d' ' -f1)), not on an x86_64 machine (SELFBUILD.txt)."
    else
        provenance="They were built and tested on aarch64 Linux ($(sed -n 's/^os-release: //p' "$rec_dir/environment.txt" | head -1), in a container; SELFBUILD.txt)."
    fi
    install_text="Unpack anywhere (tar -xzf nazm-$triple.tar.gz) and put bin/ on PATH: \`nazm\` finds its stages,
libexec/nazm/, beside the bin/ that PATH names (or set NAZM_LIBEXEC to that directory). Started by
its full path with its bin/ not on PATH, \`nazm build\` and \`nazm run\` cannot find them yet and stop,
asking for NAZM_LIBEXEC (docs/user/limitations.md). The standard library and the runtime are inside
bin/nazm.

\`nazm run --interpret\`, \`nazm check\`, \`nazm fmt\` and the language service need nothing more.
\`nazm build\` and \`nazm run\` write native code through clang, which must be on PATH, with the C
library's headers and start files: on Debian or Ubuntu, apt-get install clang libc6-dev (on Fedora,
clang glibc-devel). Rust is never needed. The binaries need glibc $glibc or later.

These are release builds (--release): stack canaries, position-independent executables (PIE), full
RELRO (bound now, GNU_RELRO), a stack that is not executable, stripped; each of nazm's own programs
stops at a counted heap of 2 GiB. A program you build with \`nazm build --release\` is hardened the
same way. Linux has no signature step: check the archive against SHA256SUMS.

$provenance

\`nazm build --backend nazm\` (EXPERIMENTAL) compiles with Nazm's own code generator,
libexec/nazm/nzcg, which must stay where it is beside bin/."
fi
cat > "$dir/INSTALL.txt" <<TXT
nazm $version, prebuilt for $triple.

$install_text

How these binaries were built, and how to check that they are what the self-build made, is in
SELFBUILD.txt. What this host has shown is in docs/user/support.md.
TXT

case $kind in
    macos) self_build=toolchain/selfbuild/host-selfbuild.sh toolchain_words="SDK and clang" builder_os= ;;
    windows) self_build=toolchain/selfbuild/host-selfbuild.sh toolchain_words="SDK and clang" builder_os=macOS ;;
    linux) self_build="\`cargo xtask contained linux-selfbuild\`" toolchain_words="image, clang and C library" builder_os= ;;
    linux-x86) self_build="\`cargo xtask contained linux-x86-build\`, then \`--platform amd64 linux-x86-run\`" toolchain_words="image, clang and C library" builder_os="aarch64 Linux" ;;
esac
{
    cat <<TXT
nazm $version for $triple: how the binaries in this archive were built (R8 slice 18, the cut-over)

Every binary here was built by Nazm$([ -z "$windows_cc$cross_lld" ] || printf '%s' ", but those in libexec/nazm/cc, which are
llvm-mingw's (the \`bundled\` lines below)"). The chain starts at the seed, the Rust implementation of the
same commit (\`cargo build -p nazm-cli\`): the seed builds the builder (stage 0: \`nazm\`, its pipeline
and its code generator); stage 0 builds the nine programs of toolchain/selfbuild/programs.txt
(stage 1); stage 1 builds them again (stage 2), and stage 2 again (stage 3). Stages 1, 2 and 3 are
the same bytes: the toolchain built by itself is itself. The seed is not in this archive.
TXT
    if [ $kind = macos ]; then
        cat <<TXT
What ships is stage 3, in the release configuration (--release: canaries, PIE, stripped, ad hoc
signed; --heap-limit 2G; the LLVM backend), each file renamed but its bytes unchanged.
TXT
    elif [ $kind = linux ]; then
        cat <<TXT
The chain ran in the contained runner's aarch64 Linux ($(sed -n 's/^os-release: //p' "$rec_dir/environment.txt" | head -1), a 4 GiB cgroup, no network:
toolchain/selfbuild/linux-selfbuild.sh). What ships is stage 3, in the release configuration
(--release: canaries, a PIE, full RELRO, a stack that is not executable, stripped; --heap-limit 2G;
the LLVM backend), each file renamed but its bytes unchanged.
TXT
    elif [ $kind = linux-x86 ]; then
        cat <<TXT
What ships was built by the aarch64 Linux stage 3 below (itself a fixpoint) for $triple
(toolchain/selfbuild/linux-x86-selfbuild.sh: --release, --heap-limit 2G, the LLVM backend, linked
against Debian's amd64 cross C library), twice, the two builds the same bytes. They then ran in an
x86_64 Linux container under emulation, and answered every question the aarch64 programs were asked
as they did, byte for byte. The emulation (the record's \`emulation\` line):
  $emulation
It is not a fixpoint on x86_64: no x86_64-native self-build has been made, and nothing was timed
under emulation.
TXT
    else
        cat <<TXT
What ships was built by the macOS stage 3 below (itself a fixpoint) for $triple (--objects,
linked by MinGW-w64), twice, the two builds the same bytes. It is not a fixpoint on Windows: no
Windows-native self-build has been made. These images are not hardened and not signed.

libexec/nazm/cc was not built here. Its files are copied from
$(sed -n 's/^url //p' "$root/scripts/windows-cc/FILES.txt")
(SHA-256 $(sed -n 's/^sha256 //p' "$root/scripts/windows-cc/FILES.txt"))
as scripts/windows-cc/FILES.txt lists them, unchanged.
TXT
    fi
    if [ -n "$cross_lld" ]; then
        cat <<TXT

libexec/nazm/cc, the linker for other systems' programs, was not built here. Its files are copied from
$(sed -n 's/^url //p' "$root/scripts/cross-kits/LLD.txt")$(sed -n "s/^$triple \([^ ]*\) .*/\1/p" "$root/scripts/cross-kits/LLD.txt")
(SHA-256 $(sed -n "s/^$triple [^ ]* \([^ ]*\) .*/\1/p" "$root/scripts/cross-kits/LLD.txt"))
as scripts/cross-kits/LLD.txt lists them, unchanged.
TXT
    fi
    if [ -n "$kits" ]; then
        cat <<TXT

libexec/nazm/kits holds what those programs are linked with (the \`kit\` lines below). The Linux and macOS
kits hold names and versions and a start file, and no library's code: scripts/cross-kits/make.py makes
them from the texts beside it.
TXT
        [ $kind = windows ] || cat <<TXT
The Windows kit's libraries are copied from
$(sed -n 's/^url //p' "$root/scripts/windows-cc/FILES.txt")
(SHA-256 $(sed -n 's/^sha256 //p' "$root/scripts/windows-cc/FILES.txt"))
unchanged.
TXT
    fi
    cat <<TXT

To check it: in a checkout of source-commit, \`sh scripts/source-digest.sh\` prints build-input-digest;
\`scripts/verify-selfbuild.sh ARCHIVE\` checks every shipped file against the lines below, and
\`scripts/verify-selfbuild.sh ARCHIVE OUT\` also against your own self-build OUT of that commit
($self_build, the same $toolchain_words as the environment below: nothing
is claimed across machines or toolchains).

schema nazm.release-selfbuild/1
triple $triple
version $version
source-commit $commit
source-tree-clean $clean
build-input-digest $digest
seed-sha256 $(field seed-sha256 "$rec")
${lines}
the self-build's record (fixpoint.txt):
$(sed 's/^/  /' "$rec")
TXT
    if [ -n "$builder_lines" ]; then printf '\nthe builder'"'"'s record (the %s self-build that made the builder):\n%s\n' "$builder_os" "$builder_lines"; fi
    # The environment, without PATH: a machine's own directories are not the release's business.
    printf '\nthe environment (environment.txt, PATH left out):\n'
    grep -v '^PATH=' "$rec_dir/environment.txt" | sed 's/^/  /'
} > "$dir/SELFBUILD.txt"
find "$dir" -type f ! -path '*/bin/*' ! -path '*/libexec/*' -exec chmod 0644 {} +
find "$dir" -type d -exec chmod 0755 {} +

python3 -I "$root/scripts/reproducible-tar.py" "$stage" "$top" "$outdir/$top.tar.gz" "$SOURCE_DATE_EPOCH"
# The provenance statement, from the archive's own SELFBUILD.txt (`release-trust` D2): listed, so signed, with it.
python3 -I "$root/scripts/release-provenance.py" make "$outdir/$top.tar.gz" || refuse no-provenance "the record gives no provenance statement"
(cd "$outdir" && for a in nazm-*.tar.gz nazm-*.tar.gz.intoto.json; do [ -e "$a" ] && shasum -a 256 "$a"; done) > "$outdir/SHA256SUMS.part"
mv "$outdir/SHA256SUMS.part" "$outdir/SHA256SUMS"
say "$outdir/$top.tar.gz ($(sha256_of "$outdir/$top.tar.gz"))"
printf '%s' "$lines" | sed 's/^/  /'
say "SHA256SUMS lists $(grep -c . "$outdir/SHA256SUMS") file(s). Nothing was uploaded, tagged or signed."
