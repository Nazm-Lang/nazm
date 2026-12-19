#!/bin/bash
# The language study's quiet window (2026-12-14): every language in compare.py, three rounds, then
# concurrency_all.sh. Main session only; nothing else may run on the host.
#
#     bash bench/compare/language-study-window.sh NAZM OUT [--runs N]
#
#   NAZM  the released `nazm` to measure (the study uses /opt/homebrew/bin/nazm 0.12.0)
#   OUT   a new or empty directory
#
# Steps:
#   0  pauses the background services first (step 1), so their load does not block the preflight
#      preflight: waits up to 2 hours for a 1-minute load under 2 with no cargo, rustc, nextest or
#      hyperfine process; refuses (exit 2) if the host never gets quiet
#   1  pauses the background services the holder allowed (knowledgeconstructiond, mediaanalysisd,
#      contactsd, sharingd, photoanalysisd) with SIGSTOP; resumes them on any exit
#   2  compare.py, rounds 1..3, each into OUT/round-K (every language, --runs N, default 5); the
#      rounds are interleaved in time so a slow drift on the host spreads across every language
#   3  concurrency_all.sh NAZM OUT/concurrency --wait
#   4  environment.txt: machine, toolchain, load before and after each step
set -uo pipefail
NAZM=$1
OUT=$2
RUNS=5
[ "${3:-}" = "--runs" ] && RUNS=${4:-5}
HERE=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)
ENV=$OUT/environment.txt
# keep the Mac awake for as long as this script runs
caffeinate -dimsu -w $$ &
load() { uptime | sed 's/.*averages*: //' | tr -d ',' | awk '{print $1}'; }
busy() { pgrep -x cargo >/dev/null || pgrep -x rustc >/dev/null || pgrep -f cargo-nextest >/dev/null || pgrep -x hyperfine >/dev/null; }
note() { echo "$(date '+%F %T') $*" | tee -a "$ENV"; }

note "host: $(sysctl -n machdep.cpu.brand_string) $(getconf _NPROCESSORS_ONLN) processors, $(sw_vers -productVersion)"
note "nazm: $("$NAZM" --version)"
note "commit: $(git -C "$HERE" rev-parse HEAD) (+ uncommitted study files)"

PAUSED=""
for s in knowledgeconstructiond mediaanalysisd contactsd sharingd photoanalysisd; do
    for p in $(pgrep -x "$s"); do kill -STOP "$p" 2>/dev/null && PAUSED="$PAUSED $p"; done
done
resume() { for p in $PAUSED; do kill -CONT "$p" 2>/dev/null; done; note "resumed:$PAUSED"; }
trap resume EXIT
note "paused:$PAUSED"

waited=0
while :; do
    l=$(load)
    if awk -v l="$l" 'BEGIN{exit !(l < 2)}' && ! busy; then break; fi
    if [ $waited -ge 7200 ]; then note "refused: load $l after 2 h"; exit 2; fi
    sleep 60; waited=$((waited + 60))
done
note "preflight ok: load $(load) after ${waited}s"


for k in 1 2 3; do
    note "round $k start, load $(load)"
    python3 "$HERE/compare.py" "$NAZM" "$OUT/round-$k" --runs "$RUNS" >"$OUT/round-$k.log" 2>&1
    note "round $k exit $?, load $(load)"
done

note "concurrency start, load $(load)"
bash "$HERE/concurrency_all.sh" "$NAZM" "$OUT/concurrency" --wait >"$OUT/concurrency.log" 2>&1
note "concurrency exit $?, load $(load)"
note "done"
