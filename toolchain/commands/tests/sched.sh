#!/bin/bash
# The scheduler suite for the shipped runtime (`openspec/changes/fan-in-and-start-up/`, tasks 0.2 and
# 0.3; design §7).
#
#     cargo xtask contained sched [CASE...]            (the only way to run it)
#     toolchain/commands/tests/sched.sh OUT [CASE...]  (inside the contained runner)
#
# The 75 scheduler tests of `crates/nazm-cli/tests/` (`scheduler.rs`, `scheduler_pool.rs`,
# `scheduler_default.rs`, `select.rs`, `concurrent.rs`, `generic_channels.rs`, `preemption.rs`) build
# their programs with the seed, so they test the seed's runtime, not `toolchain/pipeline/rtext.nz`.
# This suite takes the same programs and runs them as the Nazm toolchain builds them.
#
# `sched/tests.txt` names, for each of the 75 tests, the case that holds its program (or that it runs
# none: it checks a refusal or inspects generated code). A case is a directory `sched/cases/NAME/`: the
# program's files, `case` and the answers `expect.N`. The 75 tests' answers are what the seed's builds
# printed when those tests ran (2026-11-29, `ab5b3d78`); the `fs.*` cases are design §7.2–7.6's and
# check themselves, printing a fixed line. `case` says:
#
#     main FILE.nz                  the program
#     from PATH                     a file of the repository copied in beside it (an example the case holds
#                                   to its answer, so it is not kept twice)
#     flags FLAG...                 more `nazm build` flags (`--heap-limit 256M`)
#     timeout SECONDS               a run's deadline (120 by default)
#     builds BUILD...               fewer of the five builds below (`seed llvm0 llvm2 nazm0 nazm2`), or
#                                   `interp` too: the Nazm `nazm run --interpret`, run once a line,
#                                   compared with EXPECT.interp where there is one, else EXPECT
#     check EXPECT [FLAG...]        `nazm check [FLAG...] FILE.nz` by the Nazm `nazm`: status, stdout, stderr
#                                   (one `check` line may follow another)
#     run MODES WORKERS HOW EXPECT [VAR=VALUE ...] [ARGS=x*N]
#
# MODES is `matrix` (every scheduler: `threads`, `pool` at NAZM_WORKERS 1, 2, 4 and unset, and the
# variable unset, which is the program's policy), `threads`, `pool`, `-` (unset) or `=VALUE`
# (NAZM_SCHEDULER set to VALUE, which may be empty); WORKERS is `-` or a comma-separated list of counts
# and `default` (unset). `threads` runs once: NAZM_WORKERS means nothing to it. HOW is `exact`, or
# `sorted` where the order is the schedule's (standard output compared as a sorted multiset of
# characters), or `nostdout` where what is printed is the schedule's altogether (which receiver took
# which value: only one worker fixes it), so only the status and standard error are compared. Every run has NAZM_RESULT_REPORT=1, as cargo gives the tests (`.cargo/config.toml`), and
# nothing else from the environment that the runtime reads.
#
# Each case is built five ways: by the seed (`nazm build --no-cache`, the LLVM backend at -O0: the
# reference column, so an answer the seed's runtime no longer gives here is told apart from a
# defect of the shipped one), and by the Nazm toolchain's `nazm` (`NAZM_PIPELINE`, `NAZM_NZCG`,
# `--no-cache`) with `--backend llvm` and `--backend nazm`, each at `--opt-level 0` and `2`. A run's
# status, standard output and standard error must be the answer's, with the pool's own line
# (`nazm-pool:`, whose peak is the schedule's) left out, and the `nazm-sched:` line compared only where
# the answer has one. The memory report is compared whole. A run with NAZM_SCHED_TRACE (FS0) must also
# print exactly one well-formed `nazm-sched-trace:` line, which is then left out (its counts are the
# schedule's), and the seed does not run it; a run without it must print none.
#
# The `sv.*` cases are supervision's (`openspec/changes/supervision/`, SV1 onward): programs the seed
# refuses (its epoch is 91), so they are built by the Nazm `nazm` only, checked by it, and run by its
# interpreter beside the compiled builds; their answers are the design's, not a seed's run.
#
# The Nazm `nazm` is SCHED_STAGE/{nazm,pl,cg} when given (a self-build's stage), otherwise stage 0:
# the seed builds the builder (`toolchain/selfbuild/programs.txt`) under a 2 GiB heap limit, as the
# self-build's stage 0 does. Then:
#
#   memory  `bench/compare/nazm/idle.nz` built -O2 by the Nazm `nazm` and run under the pool with
#           1,000 and 100,000 blocked tasks; the peak resident set of each (the kernel's, from
#           `wait4`) gives the bytes per blocked task, which must stay at most SCHED_TASK_BYTES
#           (design §7.6: 1,215, the macOS figure). A memory, not a timing.
#
# Named cases skip the memory step (it runs 100,000 tasks, and a hang there would cost its 300 s).
#
# Prints a line per disagreement and a summary per build; exits 1 on any disagreement, failed build or
# memory over the bound. SCHED_JOBS cases run at once (3, at most 3). Takes no timings.

set -u

root=$(CDPATH= cd -- "$(dirname -- "$0")/../../.." && pwd)
out=${1:-/work/sched}
[ $# -gt 0 ] && shift
. "$root/toolchain/lib/stage.sh"
stage_name=sched
stage_init "$root" contained
seed=${NAZM:-$(stage_checkout_nazm "$root")}
jobs=${SCHED_JOBS:-3}
# At most three cases at once: the runner allows 512 processes, and a thread per task counts in them.
[ "$jobs" -gt 3 ] && jobs=3
bound=${SCHED_TASK_BYTES:-1215}
cases_dir="$root/toolchain/commands/tests/sched/cases"
[ -x "$seed" ] || stage_fail "build the seed first: cargo build -p nazm-cli"
command -v clang > /dev/null 2>&1 || stage_fail "clang is required: \`nazm build\` assembles the runtime's units and links with it"

rm -rf "$out"
mkdir -p "$out/runs"

# The peak resident set of one child, from `wait4` (as `selfbuild.sh` reads it), and its status.
cat > "$out/peak.c" << 'EOF'
#include <stdio.h>
#include <stdlib.h>
#include <sys/resource.h>
#include <sys/wait.h>
#include <unistd.h>
int main(int argc, char **argv) {
    if (argc < 3) return 2;
    pid_t child = fork();
    if (child == 0) { execvp(argv[2], argv + 2); _exit(127); }
    int st = 0;
    struct rusage ru;
    while (wait4(child, &st, 0, &ru) < 0) {}
    FILE *f = fopen(argv[1], "w");
    if (f) { fprintf(f, "%ld\n", ru.ru_maxrss); fclose(f); }
    return WIFEXITED(st) ? WEXITSTATUS(st) : 128 + WTERMSIG(st);
}
EOF
cc -O1 -o "$out/peak" "$out/peak.c" || stage_fail "the peak reader did not compile"

# --- the Nazm `nazm` ------------------------------------------------------------------------------
if [ -n "${SCHED_STAGE:-}" ]; then
    stage=$SCHED_STAGE
else
    stage="$out/stage0"
    mkdir -p "$stage"
    for p in $(grep -v '^[[:space:]]*#' "$root/toolchain/selfbuild/programs.txt" | awk '$1 == "builder" { print $2 ":" $3 }'); do
        name=${p%%:*}; src=${p#*:}
        "$seed" build --no-cache --heap-limit 2G "$root/$src" -o "$stage/$name" > "$stage/$name.log" 2>&1 \
            || stage_fail "the seed did not build $src: $(tail -5 "$stage/$name.log")"
    done
fi
for b in nazm pl cg; do [ -x "$stage/$b" ] || stage_fail "no $b in $stage"; done
echo "sched: seed $("$seed" --version 2>/dev/null); the Nazm nazm from $stage; $jobs cases at once"

# --- one case ---------------------------------------------------------------------------------------
# `one CASE`: build it five ways and run every line of its `case`; one result line per run in
# $out/runs/CASE.res: `BUILD MODE WORKERS agree|disagree|unbuilt`, with the differences in CASE.log.
one() {
    c=$1
    src="$cases_dir/$c"
    w="$out/c/$c"
    mkdir -p "$w"
    res="$out/runs/$c.res"
    log="$out/runs/$c.log"
    : > "$res"; : > "$log"
    main=$(awk '$1 == "main" { print $2 }' "$src/case")
    flags=$(awk '$1 == "flags" { $1 = ""; print }' "$src/case")
    deadline=$(awk '$1 == "timeout" { print $2 }' "$src/case")
    deadline=${deadline:-120}
    cp -R "$src/." "$w/"
    for p in $(awk '$1 == "from" { print $2 }' "$src/case"); do cp "$root/$p" "$w/"; done
    builds=$(awk '$1 == "builds" { $1 = ""; print }' "$src/case")
    builds=${builds:-seed llvm0 llvm2 nazm0 nazm2}
    # `check EXPECT [FLAG...]`: the Nazm `nazm`'s `nazm check` of the program (with the flags), once per `check` line.
    while read -r _ ck cargs; do
        [ -n "$ck" ] || continue
        # shellcheck disable=SC2086
        (cd "$w" && NAZM_LIBRARY="$root/library" NAZM_PIPELINE="$stage/pl" timeout "$deadline" "$stage/nazm" check $cargs "$main" > "$w/check.stdout" 2> "$w/check.stderr" < /dev/null; echo $? > "$w/check.status")
        printf -- '--- status\n%s\n--- stdout\n' "$(cat "$w/check.status")" > "$w/check.got"
        cat "$w/check.stdout" >> "$w/check.got"
        printf -- '--- stderr\n' >> "$w/check.got"
        cat "$w/check.stderr" >> "$w/check.got"
        if cmp -s "$w/$ck" "$w/check.got"; then echo "check - - agree" >> "$res"; else
            echo "check - - disagree" >> "$res"
            { echo "$c: nazm check differs from $ck"; diff "$w/$ck" "$w/check.got" | head -40 | cut -c1-400; } >> "$log"
        fi
    done < <(awk '$1 == "check"' "$src/case")
    for b in $builds; do
        case $b in
            interp) continue ;;
            seed) (cd "$w" && "$seed" build --no-cache $flags "$main" -o "$w/$b.exe") > "$w/$b.build" 2>&1 < /dev/null ;;
            *)
                be=${b%?}; opt=${b#"$be"}
                (cd "$w" && NAZM_LIBRARY="$root/library" NAZM_PIPELINE="$stage/pl" NAZM_NZCG="$stage/cg" \
                    "$stage/nazm" build --no-cache --backend "$be" --opt-level "$opt" $flags "$main" -o "$w/$b.exe") > "$w/$b.build" 2>&1 < /dev/null ;;
        esac || { echo "$b - - unbuilt" >> "$res"; echo "$c: $b did not build: $(tail -c 400 "$w/$b.build")" >> "$log"; }
    done
    n=0
    grep '^run ' "$src/case" | while read -r _ modes workers how expect rest; do
        n=$((n + 1))
        vars=(); args=()
        for kv in $rest; do
            case $kv in
                ARGS=*)
                    a=${kv#ARGS=}
                    case $a in *'*'*) a=$(printf "%${a#*'*'}s" '' | tr ' ' "${a%%'*'*}") ;; esac
                    args=("$a") ;;
                *) vars+=("$kv") ;;
            esac
        done
        # The runs this line names: `MODE WORKERS`, `-` for unset.
        runs=()
        case $modes in
            matrix) runs=("threads -" "pool 1" "pool 2" "pool 4" "pool -" "- -") ;;
            threads) runs=("threads -") ;;
            *)
                for wk in $(echo "$workers" | tr ',' ' '); do
                    [ "$wk" = default ] && wk=-
                    runs+=("$modes $wk")
                done ;;
        esac
        for r in "${runs[@]}"; do
            m=${r% *}; wk=${r#* }
            env=(env -u NAZM_SCHEDULER -u NAZM_WORKERS -u NAZM_MEMORY_REPORT -u NAZM_SCHED_REPORT -u NAZM_TASK_STACK
                 -u NAZM_SCHED_TRACE NAZM_RESULT_REPORT=1)
            case $m in
                -) ;;
                =*) env+=("NAZM_SCHEDULER=${m#=}") ;;
                *) env+=("NAZM_SCHEDULER=$m") ;;
            esac
            [ "$wk" = - ] || env+=("NAZM_WORKERS=$wk")
            env+=(${vars[@]+"${vars[@]}"})
            traced=0
            case " ${vars[*]-} " in *' NAZM_SCHED_TRACE='*) traced=1 ;; esac
            for b in $builds; do
                if [ "$b" = interp ]; then
                    # Once a line: the scheduler means nothing to the interpreter.
                    [ "$r" = "${runs[0]}" ] || continue
                    o="$w/$n.interp"
                    (cd "$w" && timeout "$deadline" "${env[@]}" NAZM_LIBRARY="$root/library" "$stage/nazm" run --interpret "$main" ${args[@]+-- "${args[@]}"} > "$o.stdout" 2> "$o.stderr" < /dev/null; echo $? > "$o.status")
                    want="$w/$expect"
                    [ -f "$w/$expect.interp" ] && want="$w/$expect.interp"
                    { printf -- '--- status\n%s\n--- stdout\n' "$(cat "$o.status")"; cat "$o.stdout"; printf -- '--- stderr\n'; cat "$o.stderr"; } > "$o.got"
                    if cmp -s "$want" "$o.got"; then echo "interp - - agree" >> "$res"; else
                        echo "interp - - disagree" >> "$res"
                        { echo "$c: line $n, the interpreter: differs from $(basename "$want")"; diff "$want" "$o.got" | head -24 | cut -c1-400; } >> "$log"
                    fi
                    continue
                fi
                [ -x "$w/$b.exe" ] || continue
                # The seed's runtime has no trace (FS0 is the shipped runtime's).
                [ "$traced" = 1 ] && [ "$b" = seed ] && continue
                o="$w/$n.$b.$(echo "$m.$wk" | tr -c 'a-zA-Z0-9.\n-' '_')"
                (cd "$w" && timeout "$deadline" "${env[@]}" "$w/$b.exe" ${args[@]+"${args[@]}"} > "$o.stdout" 2> "$o.stderr" < /dev/null; echo $? > "$o.status")
                want="$w/$expect"
                {
                    printf -- '--- status\n%s\n--- stdout\n' "$(cat "$o.status")"
                    cat "$o.stdout"
                    printf -- '--- stderr\n'
                    if grep -q '^nazm-sched: ' "$want"; then grep -v '^nazm-pool: \|^nazm-sched-trace: ' "$o.stderr"
                    else grep -v '^nazm-pool: \|^nazm-sched: \|^nazm-sched-trace: ' "$o.stderr"; fi
                } > "$o.got"
                # Under NAZM_SCHED_TRACE, exactly one trace line of the FS0 form, whose counts are the
                # schedule's; without it, none.
                tl=$(grep -c '^nazm-sched-trace: ' "$o.stderr")
                tf=$(grep -cE '^nazm-sched-trace: send_free=[0-9]+ send_locked=[0-9]+ recv_free=[0-9]+ recv_locked=[0-9]+ cas_failed=[0-9]+ park_send=[0-9]+ park_recv=[0-9]+ chan_wake=[0-9]+ task_park=[0-9]+ signal=[0-9]+ steal=[0-9]+ stolen=[0-9]+ spin_found=[0-9]+ spin_empty=[0-9]+ sleep=[0-9]+ join_wait=[0-9]+ spawn_locked=[0-9]+ spawn_inbox=[0-9]+ wake_near=[0-9]+ wake_across=[0-9]+ help=[0-9]+ threads=[0-9]+( (w[0-9]+|t)=[0-9]+(,[0-9]+){20})+$' "$o.stderr")
                if [ "$traced" = 1 ] && [ "$tf" != 1 -o "$tl" != 1 ]; then echo "--- trace: $tl lines, $tf well formed" >> "$o.got"; fi
                if [ "$traced" = 0 ] && [ "$tl" != 0 ]; then echo "--- trace: $tl lines unasked" >> "$o.got"; fi
                if [ "$how" = nostdout ]; then
                    sed '/^--- stdout$/,/^--- stderr$/{/^--- /!d;}' "$want" > "$o.want"
                    sed '/^--- stdout$/,/^--- stderr$/{/^--- /!d;}' "$o.got" > "$o.got.cut"; mv "$o.got.cut" "$o.got"
                elif [ "$how" = sorted ]; then
                    sortout() {
                        s=0
                        while IFS= read -r l; do
                            case $l in '--- stdout') s=1; echo "$l"; continue ;; '--- stderr') s=0 ;; esac
                            if [ "$s" = 1 ]; then printf '%s' "$l" | fold -w1 | sort | tr -d '\n'; echo; else echo "$l"; fi
                        done < "$1"
                    }
                    sortout "$want" > "$o.want"; sortout "$o.got" > "$o.got.sorted"; mv "$o.got.sorted" "$o.got"
                else
                    cp "$want" "$o.want"
                fi
                if cmp -s "$o.want" "$o.got"; then
                    echo "$b $m $wk agree" >> "$res"
                else
                    echo "$b $m $wk disagree" >> "$res"
                    { echo "$c: line $n, $b, NAZM_SCHEDULER ${m}, NAZM_WORKERS ${wk}: differs from $expect"
                      diff "$o.want" "$o.got" | head -24 | cut -c1-400; } >> "$log"
                fi
            done
        done
    done
}
export -f one
export out cases_dir seed stage root

if [ $# -gt 0 ]; then list=("$@"); else list=($(ls "$cases_dir")); fi
printf '%s\n' "${list[@]}" | xargs -P "$jobs" -I{} bash -c 'one "$1"' _ {}

# --- memory per blocked task (design §7.6) ----------------------------------------------------------
mem=ok
mw="$out/memory"
mkdir -p "$mw"
if [ $# -gt 0 ]; then
    # Named cases only (a mutant's killer, a quick look): the memory step waits for the whole suite.
    mem=ok; echo "memory: skipped, cases named"
elif NAZM_LIBRARY="$root/library" NAZM_PIPELINE="$stage/pl" NAZM_NZCG="$stage/cg" \
    "$stage/nazm" build --no-cache --opt-level 2 "$root/bench/compare/nazm/idle.nz" -o "$mw/idle" > "$mw/build" 2>&1 < /dev/null; then
    for n in 1000 100000; do
        env -u NAZM_WORKERS NAZM_SCHEDULER=pool timeout 300 "$out/peak" "$mw/$n.kib" "$mw/idle" "$n" > "$mw/$n.out" 2>&1 < /dev/null \
            || { mem=failed; echo "memory: idle $n did not end well: $(head -c 300 "$mw/$n.out")"; }
    done
    if [ "$mem" = ok ]; then
        a=$(cat "$mw/1000.kib"); z=$(cat "$mw/100000.kib")
        per=$(( (z - a) * 1024 / 99000 ))
        echo "memory: idle 1,000 tasks ${a} KiB, 100,000 tasks ${z} KiB peak resident: $per bytes a blocked task (bound $bound)"
        [ "$per" -le "$bound" ] || mem=over
    fi
else
    mem=unbuilt; echo "memory: idle.nz did not build: $(tail -c 400 "$mw/build")"
fi

# --- the summary -----------------------------------------------------------------------------------
cat "$out"/runs/*.log
total=$(cat "$out"/runs/*.res | wc -l)
for b in seed llvm0 llvm2 nazm0 nazm2 interp check; do
    a=$(cat "$out"/runs/*.res | awk -v b="$b" '$1 == b && $4 == "agree"' | wc -l)
    d=$(cat "$out"/runs/*.res | awk -v b="$b" '$1 == b && $4 == "disagree"' | wc -l)
    u=$(cat "$out"/runs/*.res | awk -v b="$b" '$1 == b && $4 == "unbuilt"' | wc -l)
    echo "sched: $b: $a runs agree, $d disagree; $u cases not built"
done
bad=$(cat "$out"/runs/*.res | awk '$4 != "agree"' | wc -l)
echo "sched: ${#list[@]} cases, $total results, $bad not agreeing; memory $mem"
[ "$bad" -eq 0 ] && [ "$mem" = ok ]
