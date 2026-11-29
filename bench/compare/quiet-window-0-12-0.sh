#!/bin/bash
# The 0.12.0 quiet window, in one command (the holder's decision of 2026-11-29, openspec
# fan-in-and-start-up H1 and design section 8; small-object-allocator tasks 4.1; fan-in-and-start-up 0.5).
#
#     bash bench/compare/quiet-window-0-12-0.sh NAZM XTASK OUT [--dry-run]
#
#   NAZM   the toolchain `nazm` to measure (one binary: both sides of the allocator A/B come from it)
#   XTASK  the xtask binary (`cargo build -p xtask`; CARGO_TARGET_DIR/debug/xtask): it gives `host-run`
#   OUT    a new or empty directory; everything is written under it
#
# Nazm's programs are built with `--heap-limit 2G` and timed on the macOS host, one at a time, through
# `XTASK host-run` (wall time and peak memory from its report line). The other languages are timed as
# compare.py and concurrency_all.sh always did. Nothing else runs on the host.
#
# Steps, in order (a step that fails is recorded in OUT/steps.txt and the next still runs):
#   0  preflight: refuses (exit 2, nothing started) when the 1-minute load is 2 or more, a cargo, rustc,
#      nextest, hyperfine or nazm-built process runs, a nazm-contained container runs, another host-run
#      holds the host, or the host-run withdrawal marker exists
#   1  allocator A/B: bintrees depth 18 built from the same toolchain with and without `--no-moves`,
#      run interleaved A B A B ... 10 times each through host-run (wall, peak); then compare.py
#      `--only bintrees --runs 10 --langs Nazm,C,Rust,Go --host-run` for the context
#   2  fan-in and start-up profile (fan-in-and-start-up 0.5): `spawn` at NAZM_WORKERS 1, 2, 4, 10 and
#      `fanin` at producers 1, 2, 4, 8, 16 x NAZM_WORKERS 1, 2, 4, 10, with NAZM_SCHED_TRACE=1, 5 runs
#      after 1 warm-up each: every wall time and every `nazm-sched-trace:` line in profile.tsv; then one
#      `sample` call-stack profile of spawn and of fanin (default workers, 8 producers)
#   3  concurrency_all.sh NAZM OUT/concurrency with NAZM_HOST_RUN set (a refusal there is its own
#      step's failure; it checks the load again itself)
#   4  summary: environment.txt (machine, commit, toolchain build, load before and after)
#
# Expected duration: about 60 to 90 minutes with the machine otherwise idle (estimate from the earlier
# rounds, not a measurement): step 1 about 10 to 15 minutes (the other languages' builds), step 2 about
# 5 to 8, step 3 about 40 to 60 (its builds of nine languages, 3 rounds of httpd at 10 s each with the
# load settled between). `--dry-run` prints what would be run and the preflight it would make, and
# starts nothing.
#
# The Nazm-built `nazm` finds its programs through the environment: set NAZM_PIPELINE and NAZM_NZCG to
# the self-build's stage3/pl and stage3/cg, and NAZM_LIBRARY to the checkout's library/. QW_ONLY, a
# space-separated subset of `ab bintrees profile concurrency`, runs only those steps (a rerun of one).
set -uo pipefail
NAZM_ARG=${1:-}; XTASK_ARG=${2:-}; OUT_ARG=${3:-}; MODE=${4:-}
if [ -z "$NAZM_ARG" ] || [ -z "$XTASK_ARG" ] || [ -z "$OUT_ARG" ]; then
    sed -n 2,6p "$0" | sed 's/^# \{0,1\}//'; exit 64
fi
DRY=0; [ "$MODE" = "--dry-run" ] && DRY=1
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/../.." && pwd)
abs() { echo "$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"; }
NAZM=$(abs "$NAZM_ARG"); XTASK=$(abs "$XTASK_ARG")
if [ "$DRY" = 0 ]; then
    [ -x "$NAZM" ] || { echo "no executable nazm at $NAZM" >&2; exit 64; }
    [ -x "$XTASK" ] || { echo "no executable xtask at $XTASK" >&2; exit 64; }
    mkdir -p "$OUT_ARG"
    [ -z "$(ls -A "$OUT_ARG")" ] || { echo "$OUT_ARG is not empty" >&2; exit 64; }
    OUT=$(cd "$OUT_ARG" && pwd)
else
    OUT=$OUT_ARG
fi
HOSTRUN=("$XTASK" host-run)
STEPS=$OUT/steps.txt
B=$OUT/bin
REPORT=$OUT/host-run-report.txt

say() { echo "$*"; [ "$DRY" = 1 ] || echo "$*" >>"$STEPS"; }
load() { uptime | sed 's/.*averages*: //' | tr -d ',' | awk '{print $1}'; }
# run CMD...: print it under --dry-run, else run it
run() { if [ "$DRY" = 1 ]; then echo "+ $*"; else "$@"; fi; }
busy() { pgrep -x cargo; pgrep -x cargo-nextest; pgrep -x rustc; pgrep -x hyperfine; pgrep -f "$B/nazm-" ; }
quiet() { [ -z "$(busy | tr -d ' \n')" ] && awk -v l="$(load)" 'BEGIN { exit !(l < 2) }'; }
settle() { local t=0; while ! quiet && [ $t -lt 120 ]; do sleep 5; t=$((t + 1)); done; }

# ---- 0. preflight ----
preflight() {
    local why=()
    awk -v l="$(load)" 'BEGIN { exit !(l < 2) }' || why+=("load $(load) is 2 or more")
    [ -z "$(pgrep -x cargo; pgrep -x cargo-nextest; pgrep -x rustc; pgrep -x hyperfine | tr -d ' \n')" ] || why+=("cargo, rustc, nextest or hyperfine is running")
    if command -v docker >/dev/null 2>&1; then
        [ -z "$(docker ps -q --filter label=nazm.owner=nazm-contained-runner 2>/dev/null)" ] || why+=("a nazm-contained container is running")
    else why+=("docker is not available, so a contained workload cannot be ruled out"); fi
    [ -z "$(pgrep -f ' host-run( |$)' | tr -d ' \n')" ] || why+=("a host-run is running")
    local d=${NAZM_HOST_RUN_DIR:-$HOME/.cache/nazm-host-run}
    for f in lock lock-2; do
        [ -e "$d/$f" ] && [ -n "$(lsof -t "$d/$f" 2>/dev/null)" ] && why+=("host-run lock $f is held")
    done
    [ -e "$d/withdrawn" ] && why+=("the host-run withdrawal marker exists: $d/withdrawn")
    [ "${NAZM_CONTAINED:-}" = "" ] && [ "${NAZM_ALLOW_UNCONTAINED:-}" = "" ] || why+=("NAZM_CONTAINED or NAZM_ALLOW_UNCONTAINED is set")
    if [ ${#why[@]} -gt 0 ]; then
        printf 'REFUSED: %s\n' "${why[@]}" >&2
        return 1
    fi
}
if [ "$DRY" = 1 ]; then
    echo "# dry run: nothing is started. Preflight would refuse unless: 1-minute load < 2, no cargo/rustc/nextest/hyperfine,"
    echo "# no nazm-contained container (docker ps -q --filter label=nazm.owner=nazm-contained-runner), no other host-run (process or"
    echo "# lock file), no withdrawal marker, NAZM_CONTAINED and NAZM_ALLOW_UNCONTAINED unset."
    echo "# preflight now would say: $(preflight 2>&1 | tr '\n' ' ' || true)"
else
    preflight || { echo "nothing started" >&2; exit 2; }
    mkdir -p "$B"
fi
LOAD_BEFORE=$(load)
say "window start $(date -u +%Y-%m-%dT%H:%M:%SZ), load $LOAD_BEFORE"

step() { # NAME CMD...: run, log its status
    local name=$1; shift
    say "== $name"
    if [ "$DRY" = 1 ]; then if declare -F "$1" >/dev/null; then "$@"; else run "$@"; fi; return; fi
    "$@"; local rc=$?
    say "-- $name: exit $rc, load $(load)"
}

# hr WALL_OUT PEAK_OUT -- CMD...: one run through host-run; appends wall seconds and peak bytes
hr_once() { # STDERR_FILE CMD... -> echoes "wall peak"
    local err=$1; shift
    : >"$REPORT"
    "${HOSTRUN[@]}" --deadline-secs 900 --report "$REPORT" -- "$@" >/dev/null 2>"$err"
    local line; line=$(tail -1 "$REPORT")
    local w p
    w=$(echo "$line" | sed -n 's/.*; wall \([0-9.]*\) s.*/\1/p')
    p=$(echo "$line" | sed -n 's/.*peak resident \([0-9]*\) bytes.*/\1/p')
    echo "${w:-NA} ${p:-NA}"
}

# ---- 1. allocator A/B ----
ab() {
    local d=$OUT/allocator-ab; run mkdir -p "$d"
    run "$NAZM" build --opt-level 2 --heap-limit 2G "$HERE/nazm/bintrees.nz" -o "$d/bintrees-moves" || return 1
    # `--no-moves` is the pipeline's flag, not `nazm build`'s: the B side is built through a wrapper named
    # by NAZM_PIPELINE that passes it to the real pipeline (its flags come before the mode).
    local pl=${NAZM_PIPELINE:-}
    if [ "$DRY" = 0 ]; then
        [ -n "$pl" ] && [ -x "$pl" ] || { say "1a: NAZM_PIPELINE must name the toolchain's pipeline (stage3/pl)"; return 1; }
        mkdir -p "$B"
        printf '#!/bin/sh\nexec "%s" --no-moves "$@"\n' "$pl" >"$B/pl-no-moves" && chmod +x "$B/pl-no-moves"
    fi
    run env NAZM_PIPELINE="$B/pl-no-moves" "$NAZM" build --opt-level 2 --heap-limit 2G "$HERE/nazm/bintrees.nz" -o "$d/bintrees-nomoves" || return 1
    if [ "$DRY" = 1 ]; then
        echo "+ 10 x interleaved: host-run bintrees-moves 18, host-run bintrees-nomoves 18 (after 1 warm-up each) -> $d/ab.tsv"
        return
    fi
    printf 'side\trun\twall_s\tpeak_bytes\tload\n' >"$d/ab.tsv"
    local out
    for side in moves nomoves; do hr_once /dev/null "$d/bintrees-$side" 18 >/dev/null; done
    for i in 1 2 3 4 5 6 7 8 9 10; do
        for side in moves nomoves; do
            settle
            out=$(hr_once /dev/null "$d/bintrees-$side" 18)
            printf '%s\t%s\t%s\t%s\n' "$side" "$i" "${out% *}" "${out#* }" | awk -v l="$(load)" '{print $0 "\t" l}' >>"$d/ab.tsv"
        done
    done
    python3 -I - "$d/ab.tsv" >"$d/ab-summary.txt" <<'PYEOF'
import csv, statistics, sys
rows = list(csv.DictReader(open(sys.argv[1]), delimiter="\t"))
for side in ("moves", "nomoves"):
    t = [float(r["wall_s"]) for r in rows if r["side"] == side and r["wall_s"] != "NA"]
    m = [int(r["peak_bytes"]) for r in rows if r["side"] == side and r["peak_bytes"] != "NA"]
    if t:
        print(f"{side:8s} runs {len(t)}  median {statistics.median(t)*1000:.1f} ms  min {min(t)*1000:.1f}  max {max(t)*1000:.1f}  "
              f"peak {max(m)/1048576 if m else 0:.1f} MiB  all: {' '.join(f'{x*1000:.0f}' for x in t)}")
PYEOF
    cat "$d/ab-summary.txt"
}
only() { [ -z "${QW_ONLY:-}" ] || [[ " $QW_ONLY " == *" $1 "* ]]; }
only ab && step "1a allocator A/B, bintrees with and without --no-moves, interleaved" ab
only bintrees && step "1b bintrees against C, Rust and Go (compare.py)" \
    python3 "$HERE/compare.py" "$NAZM" "$OUT/compare-bintrees" --only bintrees --runs 10 --langs Nazm,C,Rust,Go --host-run "$XTASK"

# ---- 2. fan-in and start-up profile ----
profile() {
    local d=$OUT/profile; run mkdir -p "$d"
    run "$NAZM" build --opt-level 2 --heap-limit 2G "$HERE/nazm/spawn.nz" -o "$B/prof-spawn" || return 1
    run "$NAZM" build --opt-level 2 --heap-limit 2G "$HERE/nazm/fanin.nz" -o "$B/prof-fanin" || return 1
    if [ "$DRY" = 1 ]; then
        echo "+ for W in 1 2 4 10: NAZM_WORKERS=\$W NAZM_SCHED_TRACE=1 host-run prof-spawn 1000000   (1 warm-up + 5 runs)"
        echo "+ for P in 1 2 4 8 16, W in 1 2 4 10: NAZM_WORKERS=\$W NAZM_SCHED_TRACE=1 host-run prof-fanin \$P   (1 warm-up + 5 runs)"
        echo "+ sample <pid of prof-spawn 5000000> and <pid of prof-fanin 8>, under host-run, -> $d/sample-*.txt"
        return
    fi
    printf 'program\tproducers\tworkers\trun\twall_s\tpeak_bytes\tload\ttrace\n' >"$d/profile.tsv"
    local w p i out err
    for w in 1 2 4 10; do
        for i in 0 1 2 3 4 5; do
            settle; err=$d/err-spawn-w$w-$i.txt
            out=$(NAZM_WORKERS=$w NAZM_SCHED_TRACE=1 hr_once "$err" "$B/prof-spawn" 1000000)
            [ "$i" -eq 0 ] && { rm -f "$err"; continue; }
            printf 'spawn\t-\t%s\t%s\t%s\t%s\t%s\t%s\n' "$w" "$i" "${out% *}" "${out#* }" "$(load)" "$(grep -h 'nazm-sched-trace:' "$err" | tail -1)" >>"$d/profile.tsv"
        done
    done
    for p in 1 2 4 8 16; do
        for w in 1 2 4 10; do
            for i in 0 1 2 3 4 5; do
                settle; err=$d/err-fanin-p$p-w$w-$i.txt
                out=$(NAZM_WORKERS=$w NAZM_SCHED_TRACE=1 hr_once "$err" "$B/prof-fanin" "$p")
                [ "$i" -eq 0 ] && { rm -f "$err"; continue; }
                printf 'fanin\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$p" "$w" "$i" "${out% *}" "${out#* }" "$(load)" "$(grep -h 'nazm-sched-trace:' "$err" | tail -1)" >>"$d/profile.tsv"
            done
        done
    done
    # One call-stack profile each (design section 8 / FS0): the program runs under host-run and `sample`
    # attaches to it by name. Best effort: sample ends when the program does; not a timing.
    for prog in "spawn 5000000" "fanin 8"; do
        set -- $prog
        settle
        : >"$REPORT"
        NAZM_SCHED_TRACE=1 "${HOSTRUN[@]}" --deadline-secs 900 --report "$REPORT" -- "$B/prof-$1" "$2" >/dev/null 2>"$d/sample-$1-run.txt" &
        local hp=$! pid="" t=0
        while [ -z "$pid" ] && [ $t -lt 100 ]; do pid=$(pgrep -f "^$B/prof-$1 " | head -1); sleep 0.05; t=$((t + 1)); done
        [ -n "$pid" ] && sample "$pid" 10 1 -file "$d/sample-$1.txt" >/dev/null 2>&1
        wait $hp
    done
    python3 -I - "$d/profile.tsv" >"$d/profile-summary.txt" <<'PYEOF'
import csv, statistics, sys
rows = list(csv.DictReader(open(sys.argv[1]), delimiter="\t"))
cells = {}
for r in rows:
    if r["wall_s"] != "NA":
        cells.setdefault((r["program"], r["producers"], r["workers"]), []).append(float(r["wall_s"]))
for (prog, p, w), t in cells.items():
    print(f"{prog:6s} producers {p:>2s} workers {w:>2s}  median {statistics.median(t)*1000:7.1f} ms  min {min(t)*1000:7.1f}  max {max(t)*1000:7.1f}  "
          f"all: {' '.join(f'{x*1000:.0f}' for x in t)}")
PYEOF
}
only profile && step "2 fan-in and start-up profile (counters and wall times)" profile

# ---- 3. concurrency round ----
only concurrency && step "3 concurrency round, Nazm through host-run" \
    env NAZM_HOST_RUN="$XTASK" bash "$HERE/concurrency_all.sh" "$NAZM" "$OUT/concurrency" --wait

# ---- 4. the record ----
if [ "$DRY" = 1 ]; then
    echo "+ write $OUT/environment.txt (machine, commit, toolchain build, load before and after)"
    exit 0
fi
{
    echo "date: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "machine: $(sysctl -n machdep.cpu.brand_string 2>/dev/null || uname -m); $(getconf _NPROCESSORS_ONLN) processors; $(sysctl -n hw.memsize 2>/dev/null) bytes; $(sw_vers -productVersion 2>/dev/null); $(uname -srm)"
    echo "commit: $(git -C "$REPO" rev-parse HEAD) on $(git -C "$REPO" rev-parse --abbrev-ref HEAD); dirty paths: $(git -C "$REPO" status --porcelain | wc -l | tr -d ' ')"
    echo "nazm: $NAZM"
    echo "nazm version: $("$NAZM" --version 2>&1 | head -1)"
    echo "nazm sha256: $(shasum -a 256 "$NAZM" | cut -d' ' -f1)"
    echo "xtask: $XTASK"
    echo "xtask sha256: $(shasum -a 256 "$XTASK" | cut -d' ' -f1)"
    echo "heap limit: 2G for every Nazm build timed on the host; timing: host-run wall time (monotonic clock, spawn to reap)"
    echo "load before: $LOAD_BEFORE"
    echo "load after: $(load)"
    echo "script: $0"
} >"$OUT/environment.txt"
say "window end $(date -u +%Y-%m-%dT%H:%M:%SZ), load $(load)"
cat "$OUT/environment.txt"
