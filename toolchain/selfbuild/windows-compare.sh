#!/bin/bash
# The Windows answers held to the Mac's (`openspec/changes/r8-cut-over/design.md`, S17.6). Sourced by
# `windows-selfbuild.sh`, and run by itself on the two halves of a run made with `WSB_PART=make`:
#
#     toolchain/selfbuild/windows-compare.sh OUT GOT.tgz
#
# OUT is what `compare.tgz` of the run unpacks to, GOT.tgz what `win-part.ps1` left on the Windows host.
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    set -u
    say() { printf '%s\n' "$*"; }
    fail() { printf 'windows-compare: FAILED: %s\n' "$*" >&2; exit 1; }
    [ $# -eq 2 ] || { echo "usage: windows-compare.sh OUT GOT.tgz" >&2; exit 2; }
    out=$(CDPATH= cd -- "$1" && pwd)
    # made, tree, REMOTE: where the Mac made the run, and where the Windows host had it.
    . "$out/part.env"
    mkdir -p "$out/got" && tar -xzf "$2" -C "$out/got" || fail "$2 did not unpack"
    grep -q '^part: whole' "$out/got/host.txt" || fail "the Windows half did not run to its end: $(tail -3 "$out/got/host.txt")"
    host=$(sed -n 's/^host: //p' "$out/got/host.txt" | tr -d '\r')
    sed 's/^/  /' "$out/got/host.txt"
    tr -d '\r' < "$out/got/a.report" > "$out/win-peaks.txt"; tr -d '\r' < "$out/got/b.report" >> "$out/win-peaks.txt"
    # A program the Windows build made without the counted heap is run on neither host: its answer here is taken away.
    noheap_names=
    while IFS= read -r label; do
        rm -f "$out/want/$label.out" "$out/want/$label.err" "$out/want/$label.out.status"; noheap_names="$noheap_names $label"
    done < <(tr -d '\r' < "$out/got/skipped.txt")
fi

# --- S17.6: the comparisons -----------------------------------------------------------------------------
# A Windows answer is held to the Mac's byte for byte; where it differs only in the line ending, the
# path of the tree, the path separator or the executable's `.exe`, it is counted apart, never as equal.
# Only a path under the scratch directory has its separators made `/` (a JSON `\n` is not a path).
norm() { # FILE SIDE [exe] -> normalised text on stdout
    if [ "$2" = mac ]; then sed -e "s|$tree|@R/tree|g" -e "s|$made/cb/|@R/cb/|g" "$1"
    else tr -d '\r' < "$1" | NORM_PARTS=$(printf "%s" "$REMOTE" | tr '\\' '|') perl -pe 'BEGIN { $re = join(q{(?:\\\\\\\\|\\\\|/)}, map { quotemeta } split /\|/, $ENV{NORM_PARTS}) } s{$re((?:(?:\\\\|\\|/)[A-Za-z0-9_.\-]+)*)}{my $p = $1; $p =~ s/\\\\|\\/\//g; "\@R$p"}ge; s/\.exe\b//g if $ENV{NORM_EXE}'; fi
}
exact=0; normal=0; diff_n=0; zero=0; tlsref=0
: > "$out/differences.txt"; : > "$out/agreements.txt"
for w in "$out"/want/*.out; do
    label=$(basename "$w" .out)
    g="$out/got/got/$label.out"
    if [ ! -f "$g" ]; then diff_n=$((diff_n + 1)); echo "MISSING $label" >> "$out/differences.txt"; continue; fi
    ws=$(cat "$w.status"); gs=$(tr -d '\r\n ' < "$g.status")
    case $label in *.build | *.run) export NORM_EXE=1 ;; *) unset NORM_EXE ;; esac
    # TLS on Windows was refused (N0830) until C1b lifted it (2026-12-02); a stage built before then
    # still refuses it: counted apart, by name.
    if [ "$gs" = 1 ] && grep -q '^error\[N0830\]: TLS has no binding for `x86_64-pc-windows-gnu`' "$out/got/got/$label.err"; then
        tlsref=$((tlsref + 1)); echo "refused-by-decision $label (N0830 on Windows, status $ws on the Mac)" >> "$out/agreements.txt"; continue
    fi
    if [ "$ws" = "$gs" ] && cmp -s "$w" "$g" && cmp -s "$out/want/$label.err" "$out/got/got/$label.err"; then
        exact=$((exact + 1)); [ "$ws" = 0 ] && zero=$((zero + 1)); echo "exact $label status $ws" >> "$out/agreements.txt"; continue
    fi
    if [ "$ws" = "$gs" ] && [ "$(norm "$w" mac)" = "$(norm "$g" win)" ] && [ "$(norm "$out/want/$label.err" mac)" = "$(norm "$out/got/got/$label.err" win)" ]; then
        normal=$((normal + 1)); [ "$ws" = 0 ] && zero=$((zero + 1)); echo "normalised $label status $ws" >> "$out/agreements.txt"; continue
    fi
    diff_n=$((diff_n + 1))
    {
        echo "DIFFER $label (status $ws vs $gs)"
        diff <(norm "$w" mac) <(norm "$g" win) | head -8
        diff <(norm "$out/want/$label.err" mac) <(norm "$out/got/got/$label.err" win) | head -8
    } >> "$out/differences.txt"
done
pst=$(tr -d '\r\n ' < "$out/got/got/probe-fe.out.status" 2> /dev/null)
if [ "$pst" = 2 ] && grep -q 'error\[N0406\]' "$out/got/got/probe-fe.err"; then
    say "S17.4 heap probe on $host: the front end built with a 256 MiB heap stopped with $(tr -d '\r' < "$out/got/got/probe-fe.err" | head -1)"
else
    say "S17.4 heap probe on $host: FAILED: status $pst, $(head -c 300 "$out/got/got/probe-fe.err" 2> /dev/null)"; diff_n=$((diff_n + 1))
fi
for r in $noheap_names; do say "  not run (no counted heap): $r"; done
say "S17.6: $exact answers identical to the Mac's byte for byte, $normal equal after normalising line endings, paths and .exe, $diff_n differ, $tlsref refused on Windows by decision (TLS, N0830) ($zero of the agreeing answers have status 0; each listed in $out/agreements.txt, differences in $out/differences.txt)"
grep '^DIFFER\|^MISSING' "$out/differences.txt" | head -40
say "memory on $host (win-run, peak commit of one process, MiB): largest $(grep -o 'peak commit [0-9]*' "$out/win-peaks.txt" | awk '{ if ($3 > m) m = $3 } END { printf "%.1f", m / 1048576 }')"
[ "$diff_n" -eq 0 ] || fail "$diff_n answers differ"
