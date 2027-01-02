#!/usr/bin/env bash
# `nazm test --coverage` (`openspec/changes/testing/design.md`, D): coverage.sh NAZM
#
# `coverage/want` has what the tests of `coverage/` reach, counted by hand: each function, each line and each way of a branch.
set -u
nazm=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
cd "$(dirname "$0")/coverage" || exit 1
export NAZM_LIBRARY="${NAZM_LIBRARY:-$PWD/../../../../library}"
unset NAZM_RESULT_REPORT
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
ran=0; bad=0
check() { ran=$((ran + 1)); [ "$1" = "$2" ] || { bad=$((bad + 1)); echo "FAILED $3: got [$1], not [$2]"; }; }
same() { ran=$((ran + 1)); diff "$1" "$2" > "$work/diff" || { bad=$((bad + 1)); echo "FAILED $3:"; cat "$work/diff"; }; }

# A run that does not end is a failure. The whole group is ended: `nazm test` has each case in a process of its own.
bounded() {
  perl -e 'my $s = shift; my $p = fork; if (!$p) { setpgrp(0, 0); exec @ARGV or exit 127 }
    my $end = sub { kill "KILL", -$p; exit 142 }; $SIG{$_} = $end for qw(ALRM INT TERM); alarm $s;
    waitpid $p, 0; exit($? & 127 ? 128 + ($? & 127) : $? >> 8)' "$limit" "$@"
}
limit=120

bounded "$nazm" test --interpret-only --fuzz 5 --coverage --coverage-out "$work/lcov" app more more/sub > "$work/out" 2> /dev/null
check "$?" 1 "the status, one program calling C"
check "$(grep -c '^ok ' "$work/out")" 14 "the cases that pass"
same want/lcov "$work/lcov" "LCOV"
sed -n '/^coverage:/,$p' "$work/out" > "$work/report"
same want/report "$work/report" "the report"

# Asked for or not, the cases come out the same, and the report goes where it does not mix with them.
bounded "$nazm" test --interpret-only app/shapes_test.nz > "$work/plain" 2> /dev/null
check "$?" 0 "the status without coverage"
bounded "$nazm" test --interpret-only --coverage app/shapes_test.nz 2> /dev/null | sed '/^coverage:/,$d' > "$work/with"
same "$work/plain" "$work/with" "the cases with coverage"
bounded "$nazm" test --interpret-only --coverage-out "$work/quiet" app/shapes_test.nz > "$work/with" 2> /dev/null
same "$work/plain" "$work/with" "the cases with --coverage-out alone"
check "$(grep -c '^SF:' "$work/quiet")" 2 "the files in it"
bounded "$nazm" test --interpret-only --json --coverage app/shapes_test.nz > "$work/json" 2> "$work/err"
check "$(grep -vc '^{"schema":"nazm.test/1"' "$work/json")" 0 "lines on --json's output that are no case"
check "$(grep -c '^coverage:' "$work/err")" 1 "the report beside --json"

# Other orders of tasks are not counted: the counts are those of one run of each case.
bounded "$nazm" test --interpret-only --fuzz 5 --schedules 2 --coverage-out "$work/orders" app more more/sub > /dev/null 2>&1
same want/lcov "$work/orders" "LCOV with --schedules"

bounded "$nazm" test --interpret-only --coverage-out "$work/none/lcov" app/shapes_test.nz > /dev/null 2>&1; check "$?" 3 "a file that cannot be written"
bounded "$nazm" test --coverage --summary-json app > /dev/null 2>&1; check "$?" 5 "--coverage with --summary-json"
echo "coverage: $ran checks, $bad failures"
[ "$bad" -eq 0 ]
