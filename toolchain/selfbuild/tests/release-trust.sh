#!/bin/bash
# scripts/verify-release.sh, sign-release.sh, release-provenance.py and rebuild-compare.sh on stand-in
# releases (`openspec/changes/release-trust/`). Builds nothing, runs no Nazm-built program and uses no
# network: the "programs" are lines of text, and `cosign` is a stand-in that accepts a bundle only for the
# signer, the issuer and the bytes it was made for.
#
#   release-trust.sh [PREFIX]    the cases whose names begin with PREFIX (verify, statement, sign, compare), or all
#
# Run by `cargo test -p xtask --test release`, which runs them by prefix.
set -u
here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH='' cd -- "$here/../../.." && pwd)
work=$(mktemp -d) || exit 1
trap 'rm -rf "$work"' EXIT
mkdir "$work/bin"
# The system's tools and the stand-in, never the machine's own cosign.
PATH="$work/bin:/usr/bin:/bin"
export PATH
fail() { echo "FAIL: $*"; exit 1; }
sha() { if command -v shasum > /dev/null; then shasum -a 256 "$1"; else sha256sum "$1"; fi | cut -d' ' -f1; }
who=release@example.invalid issuer=https://issuer.example.invalid
arm=aarch64-unknown-linux-gnu x86=x86_64-unknown-linux-gnu
names=$(awk '!/^[[:space:]]*#/ && NF { print $2 }' "$root/toolchain/selfbuild/programs.txt")

cat > "$work/bin/cosign" << 'C'
#!/bin/bash
command=$1; shift
while [ $# -gt 0 ]; do
    case $1 in
        --bundle) bundle=$2; shift 2 ;;
        --certificate-identity) identity=$2; shift 2 ;;
        --certificate-oidc-issuer) issuer=$2; shift 2 ;;
        --yes) shift ;;
        *) file=$1; shift ;;
    esac
done
sum=$(if command -v shasum > /dev/null; then shasum -a 256 "$file"; else sha256sum "$file"; fi | cut -d' ' -f1)
case $command in
    verify-blob) [ "$(cat "$bundle")" = "$identity $issuer $sum" ] || { echo "stand-in cosign: no match" >&2; exit 1; } ;;
    *) exit 1 ;;
esac
C
chmod +x "$work/bin/cosign"

# expect STATUS WORDS COMMAND...: the command ends with that status and says those words.
expect() {
    want=$1 words=$2; shift 2
    said=$("$@" 2>&1); got=$?
    [ "$got" -eq "$want" ] || fail "status $got, not $want: $said"
    case $said in *"$words"*) ;; *) fail "did not say \"$words\": $said" ;; esac
}

# --- the stand-ins ----------------------------------------------------------------------------------
# A source tree with a commit: what the digest reads, and the documents an archive carries.
make_source() {
    src="$work/source"
    mkdir -p "$src/scripts" "$src/toolchain/selfbuild" "$src/docs/user"
    cp "$root/scripts/source-digest.sh" "$src/scripts/"
    cp "$root/toolchain/selfbuild/programs.txt" "$src/toolchain/selfbuild/"
    for f in README.md LICENSE NOTICE THIRD-PARTY-NOTICES.md docs/user/getting-started.md docs/user/support.md; do echo "the source's $f" > "$src/$f"; done
    git -C "$src" init -q && git -C "$src" add . \
        && git -C "$src" -c user.name=test -c user.email=test@example.invalid -c commit.gpgsign=false commit -qm one || fail "git"
    commit=$(git -C "$src" rev-parse HEAD)
    digest=$(sh "$src/scripts/source-digest.sh" --root "$src")
}
identity_lines() { echo "source-commit $commit"; echo "source-tree-clean yes"; echo "build-input-digest $digest"; }
# The rebuild: $work/out/linux-selfbuild, and $work/out/linux-x86-build, as the contained runs export them.
make_rebuild() {
    a="$work/out/linux-selfbuild" b="$work/out/linux-x86-build"
    for d in "$a/stage1" "$a/stage2" "$a/stage3" "$b/x86" "$b/x86b"; do
        mkdir -p "$d"
        for n in $names; do echo "program $n for $(basename "$(dirname "$d")")" > "$d/$n"; done
    done
    printf 'kernel: one\nclang --version:\nstand-in clang 1\nlibc: glibc 2\n' > "$a/environment.txt"
    cp "$a/environment.txt" "$b/environment-build.txt"
    record_rebuild
}
record_rebuild() { # the two records, of the files as they are
    {
        echo "schema nazm.selfbuild-record/1"; echo "script linux-selfbuild.sh"; echo "target $arm"; echo "backend llvm"; echo "heap-limit 2G"; echo "stages 3"
        identity_lines; echo "seed-sha256 $(printf seed | sha /dev/stdin)"; echo "environment-sha256 $(sha "$a/environment.txt")"
        for f in "$a"/stage?/*; do echo "sha256 $(basename "$(dirname "$f")") $(basename "$f") $(sha "$f")"; done
        echo "result passed"
    } > "$a/fixpoint.txt"
    {
        echo "schema nazm.linux-x86-build/1"; identity_lines; echo "smoke no"
        (cd "$b" && for f in $(find environment-build.txt x86 x86b -type f | sort); do echo "file $(sha "$f") $f"; done)
        echo "result built"
    } > "$b/build.txt"
}
# A release of both targets in $work/rel, from the rebuild's own files: archives, statements, digests, signature.
make_release() {
    rel="$work/rel"; mkdir -p "$rel"
    for t in $arm $x86; do
        top="$work/stage/nazm-$t"
        mkdir -p "$top/bin" "$top/libexec/nazm" "$top/docs/user"
        case $t in "$arm") from=stage3 prev=stage2 dir="$a" ;; *) from=x86 prev=x86b dir="$b" ;; esac
        cp "$dir/$from/nazm" "$top/bin/nazm"; cp "$dir/$from/mcp" "$top/bin/nazm-mcp"
        cp "$dir/$from/pl" "$top/libexec/nazm/nazm-pipeline"; cp "$dir/$from/cg" "$top/libexec/nazm/nzcg"
        for f in README.md LICENSE NOTICE THIRD-PARTY-NOTICES.md docs/user/getting-started.md docs/user/support.md; do cp "$src/$f" "$top/$f"; done
        echo "install" > "$top/INSTALL.txt"
        {
            echo "How it was built."; echo
            echo "schema nazm.release-selfbuild/1"; echo "triple $t"; echo "version 9.9.9"; identity_lines
            while read -r p n; do echo "shipped $p $from $n $(sha "$top/$p")"; done << S
bin/nazm nazm
bin/nazm-mcp mcp
libexec/nazm/nazm-pipeline pl
libexec/nazm/nzcg cg
S
            echo; echo "the self-build's record (fixpoint.txt):"
            {
                echo "schema nazm.selfbuild-record/1"; echo "script stand-in.sh"; echo "target $t"; echo "backend llvm"; echo "heap-limit 2G"
                identity_lines; echo "seed-sha256 $(printf seed | sha /dev/stdin)"
                if [ "$t" = $x86 ]; then echo "builder-sha256 $(sha "$a/stage3/nazm")"; echo "builder-record-sha256 $(sha "$a/fixpoint.txt")"; fi
                echo "environment-sha256 $(sha "$a/environment.txt")"
                for n in $names; do for s in $prev $from; do echo "sha256 $s $n $(sha "$dir/$s/$n")"; done; done
                echo "result passed"
            } | sed 's/^/  /'
            if [ "$t" = $x86 ]; then echo; echo "the builder's record (stand-in):"; sed 's/^/  /' "$a/fixpoint.txt"; fi
            echo; echo "the environment (environment.txt, PATH left out):"; sed 's/^/  /' "$a/environment.txt"
        } > "$top/SELFBUILD.txt"
        pack "$t"
        python3 -I "$root/scripts/release-provenance.py" make "$rel/nazm-$t.tar.gz" || fail "no statement for $t"
    done
    list; sign
}
pack() { python3 -I "$root/scripts/reproducible-tar.py" "$work/stage" "nazm-$1" "$rel/nazm-$1.tar.gz" 1 || fail "pack"; }
list() { (cd "$rel" && for f in nazm-*; do echo "$(sha "$f")  $f"; done) > "$rel/SHA256SUMS"; }
sign() { echo "$who $issuer $(sha "$rel/SHA256SUMS")" > "$rel/SHA256SUMS.sigstore.json"; }
make_all() { make_source; make_rebuild; make_release; }

verify() { bash "$root/scripts/verify-release.sh" "$rel" "$who" "$issuer"; }
compare() { bash "$root/scripts/rebuild-compare.sh" compare "$rel" "$src" "$work/out" "$1" "$work/result"; }

# --- verify-release.sh --------------------------------------------------------------------------------
verify_ok() { expect 0 "verified: 2 archive(s), each with its provenance, signed by $who" verify; }
# One archive of a release is enough, and what the signature does not cover is said.
verify_one_archive() {
    rm "$rel/nazm-$x86".*; echo '{}' > "$rel/sbom.json"
    expect 0 "not covered by the signature, not checked: sbom.json" verify
}
verify_tampered_archive() { printf x >> "$rel/nazm-$arm.tar.gz"; expect 5 "nazm-$arm.tar.gz does not have the digest" verify; }
verify_tampered_statement() { printf ' ' >> "$rel/nazm-$arm.tar.gz.intoto.json"; expect 5 "nazm-$arm.tar.gz.intoto.json does not have the digest" verify; }
# Signed all the same: the signer was given a statement that is not what the archive's record says.
verify_untrue_statement() {
    sed 's/9\.9\.9/9.9.8/' "$rel/nazm-$arm.tar.gz.intoto.json" > "$work/s" && cp "$work/s" "$rel/nazm-$arm.tar.gz.intoto.json"
    list; sign
    expect 6 "does not say what the record in" verify
}
verify_statement_of_another_archive() {
    cp "$rel/nazm-$x86.tar.gz.intoto.json" "$rel/nazm-$arm.tar.gz.intoto.json"
    list; sign
    expect 6 "is about another archive" verify
}
verify_missing_statement() { rm "$rel/nazm-$arm.tar.gz.intoto.json"; expect 6 "nazm-$arm.tar.gz.intoto.json, the provenance statement" verify; }
verify_wrong_identity() {
    # DIR/SIGNER names who did sign: it is not asked.
    printf 'identity other@example.invalid\nissuer %s\n' "$issuer" > "$rel/SIGNER"
    echo "other@example.invalid $issuer $(sha "$rel/SHA256SUMS")" > "$rel/SHA256SUMS.sigstore.json"
    expect 4 "SHA256SUMS is not signed by $who" verify
}
verify_no_identity() {
    printf 'identity %s\nissuer %s\n' "$who" "$issuer" > "$rel/SIGNER"
    expect 2 "NOT VERIFIED: name the signer" bash "$root/scripts/verify-release.sh" "$rel"
}
verify_missing_signature() { rm "$rel/SHA256SUMS.sigstore.json"; expect 3 "this release is not signed" verify; }
verify_resigned_list() { printf x >> "$rel/nazm-$arm.tar.gz"; list; expect 4 "is not signed by" verify; }
verify_unlisted_file() { echo x > "$rel/extra.txt"; expect 5 "extra.txt is not listed in SHA256SUMS" verify; }
verify_no_archive() { rm "$rel"/nazm-*; expect 5 "there is no archive" verify; }
verify_bad_list() { echo "$(sha "$rel/SHA256SUMS")  ../nazm" >> "$rel/SHA256SUMS"; sign; expect 5 "a line that is not a digest and a file name" verify; }
verify_without_cosign() {
    rm "$work/bin/cosign"
    if command -v cosign > /dev/null; then echo "skipped: a cosign in /usr/bin"; return; fi
    expect 2 "cosign is not installed, so the signature was not checked" verify
    expect 2 "not checked: who wrote SHA256SUMS" verify
    printf x >> "$rel/nazm-$arm.tar.gz"
    expect 5 "does not have the digest" verify
}
# sign-release.sh signs no archive without its statement (the stand-in has no sign-blob: it is not reached).
sign_needs_the_statement() {
    rm "$rel/nazm-$arm.tar.gz.intoto.json"; list
    expect 3 "nazm-$arm.tar.gz has no provenance statement" bash "$root/scripts/sign-release.sh" "$rel"
}
# Files copied into an archive, not built, are named with where they came from, or there is no statement.
statement_names_bundled_files() {
    sb="$work/stage/nazm-$arm/SELFBUILD.txt"
    awk -v d="$digest" '{ print } /^version 9.9.9/ { print "bundled cc " d }' "$sb" > "$work/s"
    cp "$work/s" "$sb"; pack $arm
    expect 2 "does not say what they were copied from" python3 -I "$root/scripts/release-provenance.py" make "$rel/nazm-$arm.tar.gz"
    printf 'https://example.invalid/cc.zip\n(SHA-256 %s)\n\n' "$digest" | cat - "$work/s" > "$sb"; pack $arm
    expect 0 "" python3 -I "$root/scripts/release-provenance.py" make "$rel/nazm-$arm.tar.gz"
    grep -q 'https://example.invalid/cc.zip' "$rel/nazm-$arm.tar.gz.intoto.json" || fail "the bundled files are not named"
}

# --- rebuild-compare.sh -------------------------------------------------------------------------------
compare_ok() {
    for t in $arm $x86; do
        expect 0 "identical: 9 programs of $t" compare "$t"
        [ "$(tail -1 "$work/result")" = "result identical" ] || fail "the result does not say so"
        [ "$(grep -c '^same program ' "$work/result")" = 9 ] && [ "$(grep -c '^same file ' "$work/result")" = 10 ] || fail "$(cat "$work/result")"
    done
}
compare_different_program() {
    # `check` is not shipped: only the self-build's record names it.
    for d in "$a"/stage? "$b"/x86*; do echo other > "$d/check"; done; record_rebuild
    for t in $arm $x86; do
        expect 1 "DIFFERENT program check released" compare "$t"
        [ "$(tail -1 "$work/result")" = "result different" ] || fail "the result does not say so"
    done
}
compare_missing_program() {
    rm "$a"/stage?/check "$b"/x86*/check; record_rebuild
    for t in $arm $x86; do expect 1 "rebuilt missing" compare "$t"; done
}
compare_extra_program() {
    for d in "$a"/stage? "$b"/x86*; do echo more > "$d/more"; done; record_rebuild
    for t in $arm $x86; do expect 1 "DIFFERENT program more released missing" compare "$t"; done
}
compare_changed_document() { echo other > "$work/stage/nazm-$arm/README.md"; pack $arm; list; expect 1 "DIFFERENT file README.md" compare $arm; }
compare_missing_document() { rm "$work/stage/nazm-$arm/NOTICE"; pack $arm; list; expect 1 "DIFFERENT file NOTICE released missing" compare $arm; }
compare_extra_file() { echo x > "$work/stage/nazm-$arm/setup.sh"; pack $arm; list; expect 1 "DIFFERENT file setup.sh" compare $arm; }
# A rebuild that holds no program compares nothing: refused as that, whatever else is the same.
compare_empty() { rm "$b"/x86*/*; record_rebuild; expect 2 "[nothing-compared]" compare $x86; }
compare_dirty_source() { echo x > "$src/new"; expect 2 "[dirty]" compare $arm; }
compare_wrong_source() {
    git -C "$src" -c user.name=test -c user.email=test@example.invalid -c commit.gpgsign=false commit -q --allow-empty -m two
    expect 2 "[wrong-commit]" compare $arm
}
# The commit is right and the release's record names other files.
compare_wrong_digest() {
    other=$(printf other | sha /dev/stdin)
    sed "s/$digest/$other/" "$work/stage/nazm-$arm/SELFBUILD.txt" > "$work/s"; cp "$work/s" "$work/stage/nazm-$arm/SELFBUILD.txt"
    pack $arm; list
    expect 2 "[wrong-digest]" compare $arm
}
compare_rebuild_of_another_tree() {
    digest=$(printf other | sha /dev/stdin); record_rebuild
    for t in $arm $x86; do expect 2 "[wrong-rebuild]" compare "$t"; done
}
compare_broken_rebuild() {
    printf x >> "$a/stage3/nazm"; printf x >> "$b/x86/nazm"
    for t in $arm $x86; do expect 2 "[bad-rebuild]" compare "$t"; done
}
compare_wrong_archive() { printf x >> "$rel/nazm-$arm.tar.gz"; expect 2 "[wrong-archive]" compare $arm; }
compare_other_targets() { for t in aarch64-apple-darwin x86_64-apple-darwin x86_64-pc-windows-gnu; do expect 2 "[not-comparable]" compare $t; done; }

cases="verify_ok verify_one_archive verify_tampered_archive verify_tampered_statement verify_untrue_statement
verify_statement_of_another_archive verify_missing_statement verify_wrong_identity verify_no_identity
verify_missing_signature verify_resigned_list verify_unlisted_file verify_no_archive verify_bad_list verify_without_cosign
sign_needs_the_statement statement_names_bundled_files
compare_ok compare_different_program compare_missing_program compare_extra_program compare_changed_document
compare_missing_document compare_extra_file compare_empty compare_dirty_source compare_wrong_source compare_wrong_digest
compare_rebuild_of_another_tree compare_broken_rebuild compare_wrong_archive compare_other_targets"
command -v git > /dev/null && command -v python3 > /dev/null || { echo "skipped: needs git and python3"; exit 0; }
run= ran=0
for c in $cases; do case $c in "${1:-}"*) run="$run $c" ;; esac; done
[ -n "$run" ] || fail "no case begins with $1"
make_all
mkdir "$work/made"
parts="bin source out stage rel"
for p in $parts; do cp -R "$work/$p" "$work/made/$p"; done
for c in $run; do
    # Each case has the stand-ins as they were made, and its own shell.
    for p in $parts; do rm -rf "${work:?}/$p"; cp -R "$work/made/$p" "$work/$p"; done
    rm -f "$work/result"
    (trap - EXIT; "$c") || exit 1
    ran=$((ran + 1))
    echo "ok $c"
done
echo "$ran cases ok"
