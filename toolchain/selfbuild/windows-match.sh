#!/bin/bash
# Whether two Windows hosts gave the same answers: GitHub's and a PC, or one and an earlier run.
#
#     toolchain/selfbuild/windows-match.sh A/agreements.txt B/agreements.txt
#
# Each line of an `agreements.txt` is an answer held to the Mac's: its name, its status, and whether it was the Mac's
# byte for byte or after normalising. Of one commit, the two lists must be the same lines. Exit 0 only then.
set -u
[ $# -eq 2 ] && [ -s "$1" ] && [ -s "$2" ] || { echo "usage: windows-match.sh A/agreements.txt B/agreements.txt" >&2; exit 2; }
a=$(sort "$1"); b=$(sort "$2")
both=$(comm -12 <(echo "$a") <(echo "$b") | grep -c .)
only=$(comm -3 <(echo "$a") <(echo "$b"))
echo "windows-match: $(echo "$a" | grep -c .) and $(echo "$b" | grep -c .) answers, $both the same in both"
[ -z "$only" ] || { echo "$only" | head -40; echo "windows-match: FAILED: not the same"; exit 1; }
