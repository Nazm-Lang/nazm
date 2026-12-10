#!/bin/bash
# `fs.fence-pingpong` built for ARMv8.0, without LSE atomics (`openspec/changes/fan-in-and-start-up/`,
# task 1.5).
#
#     NAZM_PIPELINE=… NAZM_NZCG=… toolchain/commands/tests/sched-nolse.sh NAZM OUT [RUNS] [ARG...]
#
# On an arm64 Mac a build's `cmpxchg` is `casal`, a full barrier, which orders a sender's look at
# `waiting` after its claim of the enqueue position with or without the fence of `nz.chq_after_put`,
# so removing that fence cannot be seen there (nor on x86-64, whose `lock cmpxchg` is one too). On
# ARMv8.0 the claim is `ldaxr`/`stlxr`, which does not order the plain load after it: the fence is the
# only order. The shipped `aarch64-unknown-linux-gnu` build names no CPU, so its claim is a call to
# libgcc's `__aarch64_cas8_acq_rel`, which is that pair on a CPU without LSE (a Cortex-A72).
#
# This script makes such a build here, for this test alone: NAZM (a Nazm-built `nazm`, NAZM_PIPELINE
# and NAZM_NZCG its stage) builds the case with `--emit-ir --objects`; each unit's LLVM text is
# compiled again by `clang -mcpu=cortex-a72` (ARMv8.0) and linked; the program is refused unless it
# holds no LSE atomic and does hold `ldaxr`. Then RUNS runs (10 by default) under `threads` and the
# pool at 2, 4, 10 and the default workers, with the ARGs (by default `50000`, the case's), each
# through `cargo xtask host-run` with a deadline of SCHED_NOLSE_DEADLINE seconds (60); a run passes
# when it prints `0 wrong` and exits 0. To see the mutant killed, build NAZM_PIPELINE from
# `toolchain/pipeline/rtext.nz` with that fence removed (then restore the file). Exits 1 on any
# failed run, 2 when the program cannot be made. Takes no timings.
set -u
[ $# -ge 2 ] || { sed -n 2,22p "$0"; exit 2; }
root=$(CDPATH= cd -- "$(dirname -- "$0")/../../.." && pwd)
nazm=$1; out=$2; runs=${3:-10}; shift 2; [ $# -gt 0 ] && shift
[ $# -gt 0 ] || set -- 50000
[ "$(uname -sm)" = "Darwin arm64" ] || { echo "sched-nolse: an arm64 Mac only"; exit 2; }
rm -rf "$out"; mkdir -p "$out/obj" "$out/nolse"
hr() {
    # One host stage at a time: wait while the runner refuses for another one.
    while :; do
        (cd "$root" && cargo xtask host-run "$@") > "$out/run.out" 2> "$out/run.err"
        rc=$?
        grep -q '^host-run: refused \[\(another-stage-running\|contained-workload-running\)\]' "$out/run.err" || return $rc
        sleep 10
    done
}
case_nz=$root/toolchain/commands/tests/sched/cases/fs.fence-pingpong/pingpong.nz
NAZM_LIBRARY=$root/library hr --deadline-secs 900 -- "$nazm" build --no-cache --opt-level 2 --heap-limit 2G \
    --emit-ir --objects "$out/obj" "$case_nz" -o "$out/pp" \
    || { echo "sched-nolse: the case did not build:"; cat "$out/run.out" "$out/run.err"; exit 2; }
objs=()
for o in $(sed -n 's/^objects //p' "$out/obj/link.txt"); do
    u=${o#*-}; u=${u%.o}
    clang -O2 -Wno-override-module -c -mcpu=cortex-a72 "$out/pp.$u.ll" -o "$out/nolse/$o" || exit 2
    objs+=("$out/nolse/$o")
done
clang -O2 -o "$out/pp.nolse" "${objs[@]}" -Wl,-dead_strip || exit 2
otool -tv "$out/pp.nolse" > "$out/pp.nolse.s"
if grep -qE $'\t(cas[a-z]*|ldadd[a-z]*|ldclr[a-z]*|ldset[a-z]*|ldeor[a-z]*|swp[a-z]*)\t' "$out/pp.nolse.s" || ! grep -q ldaxr "$out/pp.nolse.s"; then
    echo "sched-nolse: the program still holds an LSE atomic, or no ldaxr"; exit 2
fi
fail=0
for spec in threads:- pool:2 pool:4 pool:10 pool:-; do
    s=${spec%%:*}; w=${spec#*:}; pass=0; bad=0
    for _ in $(seq 1 "$runs"); do
        if [ "$w" = - ]; then (unset NAZM_WORKERS; NAZM_SCHEDULER=$s hr --deadline-secs "${SCHED_NOLSE_DEADLINE:-60}" -- "$out/pp.nolse" "$@")
        else NAZM_SCHEDULER=$s NAZM_WORKERS=$w hr --deadline-secs "${SCHED_NOLSE_DEADLINE:-60}" -- "$out/pp.nolse" "$@"; fi
        if [ $? -eq 0 ] && grep -q ' 0 wrong$' "$out/run.out"; then pass=$((pass + 1)); else bad=$((bad + 1)); fi
    done
    echo "sched-nolse: $spec: $pass passed, $bad failed"
    fail=$((fail + bad))
done
[ $fail -eq 0 ]
