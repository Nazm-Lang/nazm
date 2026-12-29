#!/bin/bash
# Where the pool runs tasks, read from the scheduler's trace (`openspec/changes/handoff-placement/`).
#
#     NAZM_PIPELINE=… NAZM_NZCG=… toolchain/commands/tests/sched-placement.sh NAZM OUT [RUNS]
#
# NAZM (a Nazm-built `nazm`, NAZM_PIPELINE and NAZM_NZCG its stage) builds `placement/placement.nz` at
# -O2 with a 2 GiB heap limit; then RUNS runs (20 by default) of each check below under the pool at the
# default number of workers, each through `cargo xtask host-run` with NAZM_SCHED_TRACE=1. A run's
# first line must be the expected answer; the trace's counts decide the rest:
#
#   pair 50000       `wake_across` at most 10 (the two tasks share a worker), in at least RUNS - 2 runs
#   pingpong 50000   the same
#   fanin 8          `stolen` 0 (the producers stayed on the worker that spawned them), in at least
#                    three quarters of the runs
#   barrier 4        `stolen` at least 3 (the four spinning tasks ran at once on four workers, which
#                    only helpers woken by `nz.pool_help` make possible: every worker was asleep)
#
# Each run's counts are written to OUT/NAME.txt, and one line a check says how many runs met it. On an
# arm64 or x86-64 Mac only; a loaded host pushes runs across workers, so run it on a quiet one. To see a
# mutant killed, build NAZM_PIPELINE from `toolchain/pipeline/rtext.nz` with the mutant applied (then
# restore the file). Exits 1 when a check fails, 2 when the program cannot be made. Takes no timings.
set -u
[ $# -ge 2 ] || { sed -n 2,22p "$0"; exit 2; }
root=$(CDPATH= cd -- "$(dirname -- "$0")/../../.." && pwd)
nazm=$1; out=$2; runs=${3:-20}
[ "$(uname -s)" = Darwin ] || { echo "sched-placement: a Mac only"; exit 2; }
rm -rf "$out"; mkdir -p "$out"
hr() {
    # One host stage at a time: wait while the runner refuses for another one.
    while :; do
        (cd "$root" && cargo xtask host-run "$@") > "$out/run.out" 2> "$out/run.err"
        rc=$?
        grep -q '^host-run: refused \[\(another-stage-running\|contained-workload-running\)\]' "$out/run.err" || return $rc
        sleep 10
    done
}
NAZM_LIBRARY=$root/library hr --deadline-secs 900 -- "$nazm" build --no-cache --opt-level 2 --heap-limit 2G \
    "$root/toolchain/commands/tests/placement/placement.nz" -o "$out/placement" \
    || { echo "sched-placement: the program did not build:"; cat "$out/run.out" "$out/run.err"; exit 2; }
count() { sed -n "s/^nazm-sched-trace: .* $1=\([0-9]*\) .*/\1/p" "$out/run.err"; }
fail=0
check() {
    local name=$1 arg=$2 want=$3 field=$4 op=$5 bound=$6 need=$7 met=0 v
    : > "$out/$name.txt"
    for _ in $(seq 1 "$runs"); do
        (unset NAZM_WORKERS NAZM_SCHEDULER; NAZM_SCHED_TRACE=1 hr --deadline-secs 120 -- "$out/placement" "$name" "$arg")
        v=$(count "$field")
        echo "$(head -1 "$out/run.out") $field=${v:-none}" >> "$out/$name.txt"
        if [ "$(head -1 "$out/run.out")" = "$want" ] && [ -n "$v" ] && [ "$v" "$op" "$bound" ]; then met=$((met + 1)); fi
    done
    echo "sched-placement: $name $arg: $field $op $bound in $met of $runs runs (at least $need wanted)"
    [ $met -ge "$need" ] || fail=1
}
check pair 50000 1250025000 wake_across -le 10 $((runs - 2))
check pingpong 50000 1250025000 wake_across -le 10 $((runs - 2))
check fanin 8 19999900000 stolen -le 0 $((runs * 3 / 4))
check barrier 4 4 stolen -ge 3 $((runs - 2))
[ $fail -eq 0 ]
