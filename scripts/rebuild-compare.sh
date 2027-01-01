#!/usr/bin/env bash
# Build a release's programs again on another machine and compare them, byte for byte, with what the
# release published (`openspec/changes/release-trust/`, D1).
#
#   scripts/rebuild-compare.sh fetch RELEASE DIR TRIPLE...             download SHA256SUMS and the archives
#   scripts/rebuild-compare.sh commit DIR TRIPLE...                    print the commit they were built from
#   scripts/rebuild-compare.sh build SOURCE OUT TRIPLE...              build them again, contained
#   scripts/rebuild-compare.sh compare DIR SOURCE OUT TRIPLE [RESULT]  compare one target
#
# RELEASE is a tag (v0.13.2). SOURCE is a clean checkout of the commit `commit` printed, not this one: the
# programs are built from it, by its own scripts. `build` needs an aarch64 machine with Docker and the
# contained image, made from SOURCE (`docker build -f docker/contained.Dockerfile -t nazm-contained:1.98.1 .`);
# it runs `cargo xtask contained` under the limits every self-build has, and nothing here changes one.
# It is heavy: run it alone. `compare` builds and runs nothing.
#
# The targets are the two Linux ones, which are built in the repository's container: aarch64 by the whole
# self-build, x86_64 cross-built by its last stage (phase 1 of linux-x86-selfbuild.sh; phase 2 runs the
# programs under emulation and makes none of their bytes, so it is not needed here). The others are refused,
# saying why.
#
# Exit 0 only when every program is there on both sides and the same. 1: the comparison was made and
# something is different, missing or extra. 2: refused, nothing was shown. RESULT, a file, gets the
# comparison, its last line `result identical` or `result different`.
# What SHA256SUMS is worth is scripts/verify-release.sh's question, not this script's.
set -euo pipefail

say() { printf 'rebuild-compare: %s\n' "$*"; }
refuse() { printf 'rebuild-compare: refused [%s]: %s\n' "$1" "$2" >&2; exit 2; }
usage() { sed -n '5,8s/^# *//p' "$0" >&2; exit 2; }
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
if command -v shasum > /dev/null 2>&1; then sha256_of() { shasum -a 256 "$1" | cut -d' ' -f1; }
else sha256_of() { sha256sum "$1" | cut -d' ' -f1; }; fi
field() { sed -n "s/^$1 //p" "$2" | head -1; }

comparable() { # TRIPLE
    case $1 in
        aarch64-unknown-linux-gnu | x86_64-unknown-linux-gnu) ;;
        *-apple-darwin) refuse not-comparable "$1 is linked with Apple's SDK and compiled by Apple's clang of one Mac, which the repository does not pin: another Xcode writes other bytes, and a difference would say nothing" ;;
        x86_64-pc-windows-gnu) refuse not-comparable "$1 is cross-built by a macOS stage 3 with Apple's clang and Homebrew's MinGW-w64, which the repository does not pin: another version writes other bytes" ;;
        *) refuse not-a-release-target "$1 is not a release target" ;;
    esac
}

# The digest SHA256SUMS gives the archive, which is there and has it.
archive_of() { # DIR TRIPLE: sets archive, archive_sha
    archive="$1/nazm-$2.tar.gz"
    [ -f "$1/SHA256SUMS" ] || refuse no-sums "$1/SHA256SUMS is missing"
    [ -f "$archive" ] || refuse no-archive "$archive is missing"
    archive_sha=$(awk -v n="nazm-$2.tar.gz" '$2 == n { print $1 }' "$1/SHA256SUMS")
    [ -n "$archive_sha" ] || refuse not-listed "SHA256SUMS does not list nazm-$2.tar.gz"
    [ "$(sha256_of "$archive")" = "$archive_sha" ] || refuse wrong-archive "nazm-$2.tar.gz does not have the digest SHA256SUMS gives"
}

fetch() { # RELEASE DIR TRIPLE...
    release=$1 dir=$2; shift 2
    [[ $release =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || refuse usage "$release is not a release's tag (v0.13.2)"
    for t in "$@"; do comparable "$t"; done
    mkdir -p "$dir"
    [ -z "$(ls -A "$dir")" ] || refuse out-exists "$dir is not empty"
    get() { curl -fsSL --proto '=https' --retry 3 -o "$dir/$1" "https://github.com/Nazm-Lang/nazm/releases/download/$release/$1" || refuse no-download "$1 of $release"; }
    get SHA256SUMS
    for t in "$@"; do get "nazm-$t.tar.gz"; archive_of "$dir" "$t"; done
    say "$release: $# archive(s), each with the digest in its SHA256SUMS"
}

commit() { # DIR TRIPLE...
    dir=$1; shift
    all=
    for t in "$@"; do
        comparable "$t"
        archive_of "$dir" "$t"
        c=$(tar -xzOf "$archive" "nazm-$t/SELFBUILD.txt" | sed -n 's/^source-commit //p')
        [[ $c =~ ^[0-9a-f]{40}$ ]] || refuse bad-record "nazm-$t.tar.gz names no source commit"
        [ -z "$all" ] || [ "$all" = "$c" ] || refuse two-commits "the archives were built from different commits ($all, $c)"
        all=$c
    done
    printf '%s\n' "$all"
}

clean_source() { # SOURCE
    [ -n "$(git -C "$1" rev-parse HEAD 2> /dev/null)" ] || refuse no-source "$1 is not a git checkout"
    [ -z "$(git -C "$1" status --porcelain)" ] || refuse dirty "$1 has changes: the programs must be built from the commit alone"
}

build() { # SOURCE OUT TRIPLE...
    source=$1 out=$2; shift 2
    for t in "$@"; do comparable "$t"; done
    clean_source "$source"
    case $(uname -m) in aarch64 | arm64) ;; *) refuse arch "the self-build runs natively on aarch64, not on $(uname -m)" ;; esac
    mkdir -p "$out"
    [ -z "$(ls -A "$out")" ] || refuse out-exists "$out is not empty"
    out=$(CDPATH= cd -- "$out" && pwd)
    cd "$source"
    # The limits first: a self-build where they are not real is not run.
    cargo xtask contained probe
    cargo xtask contained linux-selfbuild
    tar -C "$out" -xzf target/linux-selfbuild/linux-selfbuild.tar.gz
    for t in "$@"; do
        [ "$t" = x86_64-unknown-linux-gnu ] || continue
        cargo xtask contained linux-x86-build
        mkdir "$out/linux-x86-build"
        tar -C "$out/linux-x86-build" -xzf target/linux-x86-build/linux-x86-build.tar.gz
    done
    say "built in $out"
}

compare() { # DIR SOURCE OUT TRIPLE [RESULT]
    dir=$1 source=$2 triple=$4 result=${5:-/dev/null}
    comparable "$triple"
    archive_of "$dir" "$triple"
    bash "$here/verify-selfbuild.sh" "$archive" > /dev/null || refuse bad-record "nazm-$triple.tar.gz is not what its own record says"
    work=$(mktemp -d)
    trap 'rm -rf "$work"' EXIT
    tar -C "$work" -xzf "$archive"
    top="$work/nazm-$triple"
    awk '/^schema nazm.release-selfbuild\/1$/ { on = 1 } on' "$top/SELFBUILD.txt" > "$work/release.txt"
    # The indented blocks as they were: the self-build's record and the environment.
    block() { awk -v h="$1" 'index($0, h) == 1 { on = 1; next } on && /^  / { print substr($0, 3); next } on { exit }' "$work/release.txt"; }
    block "the self-build's record (fixpoint.txt):" > "$work/record.txt"
    block "the environment (environment.txt" > "$work/environment.txt"

    # --- the source: the very tree the release was built from -------------------------------------
    commit=$(field source-commit "$work/release.txt") digest=$(field build-input-digest "$work/release.txt")
    [ "$(field source-tree-clean "$work/release.txt")" = yes ] || refuse dirty-release "the release was built from a tree with changes: no commit names its source"
    clean_source "$source"
    [ "$(git -C "$source" rev-parse HEAD)" = "$commit" ] || refuse wrong-commit "$source is at $(git -C "$source" rev-parse HEAD); the release was built from $commit"
    [ "$(sh "$source/scripts/source-digest.sh" --root "$source")" = "$digest" ] || refuse wrong-digest "the files in $source do not have the release's build-input digest ($digest)"

    # --- the rebuild: whole, passed, and of that tree ----------------------------------------------
    case $triple in
        aarch64-unknown-linux-gnu)
            last=stage3 built="$3/linux-selfbuild" environment=environment.txt
            rebuilt="$built/fixpoint.txt"
            bash "$here/verify-selfbuild.sh" --record "$built" > /dev/null || refuse bad-rebuild "$built is not a whole passed self-build"
            [ "$(field target "$rebuilt")" = "$triple" ] || refuse bad-rebuild "$rebuilt is for $(field target "$rebuilt")"
            ;;
        x86_64-unknown-linux-gnu)
            last=x86 built="$3/linux-x86-build" environment=environment-build.txt
            rebuilt="$built/build.txt"
            [ -f "$rebuilt" ] && [ "$(head -1 "$rebuilt")" = "schema nazm.linux-x86-build/1" ] && [ "$(tail -1 "$rebuilt")" = "result built" ] \
                && [ "$(field smoke "$rebuilt")" = no ] || refuse bad-rebuild "$built is not a whole build of the x86_64 programs"
            while read -r _ want f; do
                [ -f "$built/$f" ] && [ "$(sha256_of "$built/$f")" = "$want" ] || refuse bad-rebuild "$f is not the file $rebuilt names"
            done < <(grep '^file ' "$rebuilt")
            ;;
    esac
    [ "$(field source-commit "$rebuilt")" = "$commit" ] && [ "$(field source-tree-clean "$rebuilt")" = yes ] \
        && [ "$(field build-input-digest "$rebuilt")" = "$digest" ] || refuse wrong-rebuild "the rebuild was not made from $commit, clean, with the release's build-input digest"

    # --- the comparison ----------------------------------------------------------------------------
    : > "$work/result"
    note() { printf '%s\n' "$*" | tee -a "$work/result"; }
    note "schema nazm.rebuild-comparison/1"
    note "archive nazm-$triple.tar.gz $archive_sha"
    note "source-commit $commit"
    note "build-input-digest $digest"
    same=0 wrong=0
    hold() { # WHAT RELEASED REBUILT: one digest against the other; "" is a file that is not there
        if [ -n "$2" ] && [ "$2" = "$3" ]; then same=$((same + 1)); note "same $1 $2"
        else wrong=$((wrong + 1)); note "DIFFERENT $1 released ${2:-missing} rebuilt ${3:-missing}"; fi
    }
    # Every program of the self-build: those the release's record names, those the source names and those
    # the rebuild made are one set.
    released=$(awk -v w="$last" '$1 == "sha256" && $2 == w { print $3 }' "$work/record.txt")
    named=$(awk '!/^[[:space:]]*#/ && NF { print $2 }' "$source/toolchain/selfbuild/programs.txt")
    made=$(find "$built/$last" -type f ! -name '*.build.*' -exec basename {} \; 2> /dev/null || true)
    for n in $(printf '%s\n%s\n%s\n' "$released" "$named" "$made" | sort -u); do
        want=$(awk -v w="$last" -v n="$n" '$1 == "sha256" && $2 == w && $3 == n { print $4 }' "$work/record.txt")
        got=; [ ! -f "$built/$last/$n" ] || got=$(sha256_of "$built/$last/$n")
        hold "program $n" "$want" "$got"
    done
    programs=$same
    # Every file of the archive: a shipped program is the rebuilt one, a document is the source's. The two
    # texts release-archive.sh writes are not compared; anything else has no business there.
    for f in README.md NOTICE THIRD-PARTY-NOTICES.md docs/user/getting-started.md docs/user/support.md $(cd "$source" && ls LICENSE*); do
        [ -f "$top/$f" ] || hold "file $f" "" "$(sha256_of "$source/$f")"
    done
    while read -r f; do
        sha=$(sha256_of "$top/$f")
        n=$(awk -v p="$f" '$1 == "shipped" && $2 == p { print $4 }' "$work/release.txt")
        if [ -n "$n" ]; then
            got=; [ ! -f "$built/$last/$n" ] || got=$(sha256_of "$built/$last/$n")
            hold "file $f" "$sha" "$got"
            continue
        fi
        case $f in
            INSTALL.txt | SELFBUILD.txt) note "not-compared $f (written when the archive was packed)" ;;
            README.md | NOTICE | THIRD-PARTY-NOTICES.md | LICENSE* | docs/user/*)
                got=; [ ! -f "$source/$f" ] || got=$(sha256_of "$source/$f")
                hold "file $f" "$sha" "$got" ;;
            *) hold "file $f" "$sha" "" ;;
        esac
    done < <(cd "$top" && find . ! -type d | sed 's,^\./,,' | LC_ALL=C sort)
    # What the two machines had, for a reader of a difference: it decides nothing.
    machine() { awk '/^--- phase 2/ { exit } /^(PATH=|kernel|uname|seed|builder|cgroup)/ { next } { print }' "$1" > "$2"; }
    machine "$work/environment.txt" "$work/a"; machine "$built/$environment" "$work/b"
    while read -r l; do note "environment $l"; done < <(diff "$work/a" "$work/b" | sed -n 's/^</released/p; s/^>/rebuilt/p')

    if [ "$wrong" -eq 0 ] && [ "$programs" -gt 0 ]; then note "result identical"; else note "result different"; fi
    cp "$work/result" "$result"
    [ "$programs" -gt 0 ] || refuse nothing-compared "no program of $triple was compared"
    [ "$wrong" -eq 0 ] || { printf 'rebuild-compare: DIFFERENT: %s of the programs and files of %s\n' "$wrong" "$triple" >&2; exit 1; }
    say "identical: $programs programs of $triple, and the archive's files, built again from $commit"
}

[ $# -ge 1 ] || usage
command=$1; shift
case $command in
    fetch | build) [ $# -ge 3 ] || usage ;;
    commit) [ $# -ge 2 ] || usage ;;
    compare) [ $# -eq 4 ] || [ $# -eq 5 ] || usage ;;
    *) usage ;;
esac
"$command" "$@"
