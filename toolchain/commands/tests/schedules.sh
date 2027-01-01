#!/usr/bin/env bash
# `nazm test --schedules` and `--schedule` (`openspec/changes/testing/design.md`, E): schedules.sh NAZM
#
# Every test of `schedules/orders.nz` passes in the interpreter's own order of tasks. Four are wrong in another order, and have to
# be caught, each with a seed that gives the same failure again; the others have to pass in every order.
set -u
nazm=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
cd "$(dirname "$0")/schedules" || exit 1
export NAZM_LIBRARY="${NAZM_LIBRARY:-$PWD/../../../../library}"
unset NAZM_RESULT_REPORT
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
ran=0; bad=0
check() { ran=$((ran + 1)); [ "$1" = "$2" ] || { bad=$((bad + 1)); echo "FAILED $3: got [$1], not [$2]"; }; }
# A run that does not end is a failure. The whole group is ended: `nazm test` has each case in a process of its own.
bounded() {
  perl -e 'my $s = shift; my $p = fork; if (!$p) { setpgrp(0, 0); exec @ARGV or exit 127 }
    my $end = sub { kill "KILL", -$p; exit 142 }; $SIG{$_} = $end for qw(ALRM INT TERM); alarm $s;
    waitpid $p, 0; exit($? & 127 ? 128 + ($? & 127) : $? >> 8)' "$limit" "$@"
}
limit=300
verdicts() { grep -E '^(ok|FAIL) ' | awk '{ print $1 ":" $2 }' | paste -s -d ' ' -; }

check "$(bounded "$nazm" test --interpret-only orders.nz sockets.nz says.nz 2> /dev/null | verdicts)" \
    "ok:orders::first ok:orders::lost ok:orders::locks ok:orders::ended ok:orders::right ok:orders::alone ok:sockets::echo ok:sockets::close ok:says" "in their own order"
bounded "$nazm" test --interpret-only --schedules 40 orders.nz sockets.nz says.nz > "$work/all" 2>&1
check "$?" 1 "the status of a run that found a wrong order"
check "$(verdicts < "$work/all")" \
    "FAIL:orders::first FAIL:orders::lost FAIL:orders::locks FAIL:orders::ended ok:orders::right ok:orders::alone ok:sockets::echo ok:sockets::close FAIL:says" "in 40 orders"
check "$(bounded "$nazm" test --interpret-only --schedules 40 orders.nz sockets.nz says.nz 2>&1 | cksum)" "$(cksum < "$work/all")" "the same 40 orders again"

# Each failure's own line runs it again, and it fails with the same words.
while read -r _ _ command; do
    seed=$(echo "$command" | sed -E 's/.*--schedule ([0-9]+).*/\1/')
    found=$(grep -B 12 -F "again:    $command" "$work/all" | awk -v s="order $seed: " 'i = index($0, s) { said = substr($0, i + length(s)) } END { print said }')
    again=$(bounded "$nazm" ${command#nazm } 2> /dev/null | awk 'i = index($0, "nazm run: ") { print substr($0, i + 10); exit }')
    check "$again" "$found" "$command"
done < <(grep -n 'again:    nazm test' "$work/all" | sed 's/^[0-9]*: */x /')
check "$(grep -c 'again:    nazm test' "$work/all")" 5 "a command for each failure"

# Both ways of `first` are among the first ten orders: the seed decides, and not every seed the same.
some=""; for seed in 1 2 3 4 5 6 7 8 9 10; do some="$some $(bounded "$nazm" test --schedule $seed --filter first orders.nz 2> /dev/null | verdicts)"; done
case $some in *ok*FAIL* | *FAIL*ok*) check 1 1 "" ;; *) check "$some" "some of each" "ten orders" ;; esac

# The clock of such a run goes on only when every task waits: an hour's sleep takes none, and the shorter ends first.
limit=30
for seed in 1 2 3; do check "$(bounded "$nazm" test --schedule $seed sleeps.nz 2> /dev/null | verdicts)" "ok:sleeps::hour" "sleeps, order $seed"; done

# A program without tasks is run once more, which finds that it has none, and not forty times.
printf '#!/bin/sh\necho x >> "%s/runs"\nexec "%s" "$@"\n' "$work" "$nazm" > "$work/driver"; chmod +x "$work/driver"
NAZM_TEST_DRIVER="$work/driver" bounded "$nazm" test --interpret-only --schedules 40 --filter alone orders.nz > /dev/null 2>&1
check "$(wc -l < "$work/runs" | tr -d ' ')" 2 "runs of a test without tasks"

check "$(bounded "$nazm" test --interpret-only --json --schedules 40 --filter first orders.nz 2> /dev/null | grep -cE '"order":\{"seed":[0-9]+,"output":"first: expected 1, found 2"\},"passed":false')" 1 "the order in --json"
check "$(bounded "$nazm" test --interpret-only --summary-json --schedules 40 --filter first orders.nz 2> /dev/null | grep -cE '"native":"not_run","order":[0-9]+\}')" 1 "the order in --summary-json"
bounded "$nazm" test --schedule 1 --schedules 2 orders.nz > /dev/null 2>&1; check "$?" 5 "both options at once"
echo "schedules: $ran checks, $bad failures"
[ "$bad" -eq 0 ]
