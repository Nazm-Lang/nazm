#!/bin/bash
# The R3 pipeline against the Rust toolchain: build it with $NAZM_BUILD (the checkout's `nazm`, with
# a heap limit of at most 2 GiB), run it over every input that has Core IR, and compare its MIR with `nazm mir` and its LIR with
# `nazm lir` / `nazm lir --ops` (the reference `nazm`, $NAZM, built from main), byte for byte; and
# hold the validator to its mutants. Prints each difference's file and first differing line (or the
# pipeline's refusal), then the summary lines, over the base set and over the full set.
#
# The seed is frozen, and the shipped runtime has moved on from it (runtime ABI 52, the one-block box:
# `openspec/changes/small-object-allocator/`, task 5.2). Every comparison with the seed is taken with
# the pipeline's `--seed-boxes` (a box lowered as the seed's sequence of one) and its object keys and
# runtime digest with `--seed-runtime` (the seed's revision and runtime), so the seed still holds every
# other byte of every input. What is the toolchain's own — its runtime identity and the box programs'
# text and runtime units — is held to `tests/expected.txt` (`EXPECT=write` writes it again; a change
# to it is reviewed as a change to the runtime). `rtext.nz` is held to the crate's texts but for the
# functions `runtime_text.py`'s `OWN` names, which are the toolchain's since the freeze. The moves
# pass (design *M*) is off in the printing modes the seed is compared with; each input's moved MIR is
# held to the validator (`--moves verify`), and the mutants run on it. So is the borrow pass
# (region-allocation, design *P1*): `--moves --borrows verify`, the mutants on what it makes, and, in
# `tests/expected.txt`, the reads of its own programs that are borrows and those that are not; and the
# regions (design *R1*): `--moves --borrows --regions verify`, the mutants, and in `tests/expected.txt` what
# `pipeline regions` decides of their programs, with the units a program with one gets. The enums without a
# tag (design *H*) are off in the printing modes too, and `tests/expected.txt` holds what `--niche` gives. A kind
# of mutant made nowhere over the inputs is said, since none caught of none made shows nothing.
#
#     NAZM=PATH/TO/main/nazm [TARGET=TRIPLE] toolchain/pipeline/tests/run.sh [-v] [-j N] [FILE.nz ...]
#
# TARGET (rewrite-in-nazm 4.2, narrowed to macOS and Windows) is `x86_64-apple-darwin`,
# `aarch64-apple-darwin`, `x86_64-pc-windows-gnu` or `wasm32-wasip1` (`wasm-toolchain` W1), passed as
# `--target` to `nazm lir`, `nazm build` and the pipeline alike; unset, neither is given one and both
# use their default, the Apple silicon host's. The object cache's probe is made for TARGET
# (`probe.sh`). Windows and WASI are not linked on this host: `nazm build` writes their objects
# (`--objects`) and their IR beside `-o`. For WASI the program's units as LLVM text (`pipeline --llvm
# build`) are compared with that IR too, the runtime's units (W2) by default only (WASI takes no stack
# size or heap limit), and the object store is not compared (a freestanding build files nothing in it).
# The toolchain's own WASI runtime, which defines `nz.stack_limit` where the seed's did not
# (`wasm-toolchain` D3), is held to `tests/expected.txt` (`runtime-wasi`).
#
# The inputs: the base set — the brief's (tests/compat/v1, corpus, examples, bench/compare/nazm),
# the Nazm compiler under compiler/ and this pipeline itself — and the front end's test programs
# (toolchain/frontend-tests/inputs), which with the base set make the full set. $NAZM must print
# `nazm.core-ir/3`. Run from the repository root. Never normalises either side — the tables
# comparison leaves out the member the text comparison covers, and compares every other byte: a
# difference is a bug here or a finding to report (openspec/changes/r3-pipeline/design.md). A
# construct not ported yet stops the unit, and counts as a difference.
set -u
# The pipeline is a program written in Nazm, run here once or more per input: under the runbook
# (R6) that is contained work (`cargo xtask contained run '...'`, in parallel) or, on a macOS host,
# one program at a time through `cargo xtask host-run` (`toolchain/lib/stage.sh`).
here=$(cd "$(dirname "$0")" && pwd)
stage_name=pipeline
. "$here/../../lib/stage.sh"
stage_init "$(cd "$here/../../.." && pwd)"
NAZM=${NAZM:-$(stage_checkout_nazm "$stage_root")}
NAZM_BUILD=${NAZM_BUILD:-$NAZM}
VERBOSE=0
JOBS=4
while [ $# -gt 0 ]; do
    case "$1" in
        -v) VERBOSE=1; shift ;;
        -j) JOBS=$2; shift 2 ;;
        *) break ;;
    esac
done
TARGET=${TARGET:-}
TFLAG=${TARGET:+--target $TARGET}
export TARGET
JOBS=$(stage_jobs "$JOBS")
ROOT=$(pwd)
OUT="$ROOT/toolchain/pipeline/target"
mkdir -p "$OUT/cmp"
stage_build "$NAZM_BUILD" toolchain/pipeline/main.nz -o "$OUT/pipeline" > "$OUT/build.log" 2>&1 || {
    cat "$OUT/build.log"; echo "pipeline: the build failed"; exit 2; }
if ! python3 toolchain/pipeline/tests/runtime_table.py --check; then
    echo "pipeline: runtime.nz is not the runtime's registry; run tests/runtime_table.py"; exit 2
fi
if ! python3 toolchain/pipeline/tests/runtime_text.py --check; then
    echo "pipeline: rtext.nz is not the runtime crate's texts but for the functions runtime_text.py's OWN names; run tests/runtime_text.py"; exit 2
fi
# The pipeline's flags for every comparison with the seed (the header).
SEED="--seed-boxes"
# `sr DEADLINE PROGRAM ARGS...`: "$STAGE_RUN", but a host-run refused because another stage or a contained
# workload has the host is waited out and run again, not counted as the program's answer.
sr() {
    while :; do
        e=$(mktemp "${TMPDIR:-/tmp}/pipeline-sr.XXXXXX")
        "$STAGE_RUN" "$@" 2> "$e"
        rc=$?
        if [ "$STAGE_MODE" = host ] && grep -q '^host-run: refused \[\(another-stage-running\|contained-workload-running\)\]' "$e"; then
            rm -f "$e"; sleep 10; continue
        fi
        cat "$e" >&2; rm -f "$e"
        return $rc
    done
}
export -f sr
mkdir -p "$OUT/cache"
# The object cache (task 4.1): the backend identity and configuration this pipeline derives from
# the probe `nazm build` makes (`probe.sh`), which every object key below is computed with.
TC=$(bash toolchain/pipeline/tests/probe.sh "$OUT/pipeline" "$OUT" --seed-runtime)
# `backend ... --shipped ARG...` (the probe's one stage run in `nazm build`, 0.12.0 quiet window): exactly the
# backend's line and then `shipped ARG...`'s, as the two separate runs write them; a build that read a wrong second
# line would key no shipped unit, or a wrong one.
own_tc=$(bash toolchain/pipeline/tests/probe.sh "$OUT/pipeline" "$OUT")
for sflags in "-O0 -c" "-O2 -c --release"; do
    # shellcheck disable=SC2086
    one_run=$(sr 300 "$OUT/pipeline" $TFLAG backend "$OUT/probe.report" "$OUT/probe.ll" "$OUT/probe.o" --shipped $sflags)
    # shellcheck disable=SC2086
    alone=$(sr 300 "$OUT/pipeline" $TFLAG shipped $sflags)
    if [ -z "$alone" ] || [ "$one_run" != "$own_tc"$'\n'"$alone" ]; then
        echo "pipeline: \`backend ... --shipped $sflags\` is not \`backend\`'s line then \`shipped\`'s:"
        printf '  %s\n' "$one_run" "--- separately:" "$own_tc" "$alone"
        exit 1
    fi
done
# `--abi` (the driver's memo of the runtime's contract, `nazm build` M2): handed the contract `runtime-abi` makes, every
# stage that keys an object says what it says without the flag, and handed another, something else (the flag is read).
abi_words=$(sr 300 "$OUT/pipeline" runtime-abi)
abi_given="nazm-runtime-abi=${abi_words% *}+${abi_words#* }"
# shellcheck disable=SC2086
if [ "$(sr 300 "$OUT/pipeline" $TFLAG --abi "$abi_given" backend "$OUT/probe.report" "$OUT/probe.ll" "$OUT/probe.o")" != "$own_tc" ] \
    || [ "$(sr 300 "$OUT/pipeline" $TFLAG --abi "$abi_given" shipped -O0 -c)" != "$(sr 300 "$OUT/pipeline" $TFLAG shipped -O0 -c)" ]; then
    echo "pipeline: \`--abi\` with the runtime's own contract changes a backend or shipped identity"
    exit 1
fi
# shellcheck disable=SC2086
if [ "$(sr 300 "$OUT/pipeline" $TFLAG --abi "nazm-runtime-abi=0+other" backend "$OUT/probe.report" "$OUT/probe.ll" "$OUT/probe.o")" = "$own_tc" ]; then
    echo "pipeline: \`--abi\` is not read (another contract gave the same backend line)"
    exit 1
fi
if [ $# -gt 0 ]; then
    printf '%s\n' "$@" > "$OUT/inputs"
else
    { find tests/compat/v1 corpus examples bench/compare/nazm compiler toolchain/frontend-tests/inputs -name '*.nz' | sort
      echo toolchain/pipeline/main.nz; } > "$OUT/inputs"
fi

# One input: its results as `KIND VERDICT [DETAIL]` lines in `$o.res`.
one() {
    f=$1
    o="$OUT/cmp/$(echo "$f" | tr '/' '_')"
    r="$o.res"
    : > "$r"
    # An input with no Core IR (a program that does not check) or no MIR is not this stage's.
    if ! "$NAZM" core-ir --json --with-sources "$f" > "$o.cir" 2>/dev/null; then echo "skip" >> "$r"; return; fi
    if ! "$NAZM" mir "$f" > "$o.want" 2>/dev/null; then echo "skip" >> "$r"; return; fi
    # The validator against its mutants: every one must be caught.
    sr 300 "$OUT/pipeline" $TFLAG mutants "$o.cir" > "$o.mut" 2>&1
    grep "^missed" "$o.mut" | sed "s|^|validator: $f: |" | head -5 | sed 's/^/note /' >> "$r"
    # The moves pass (small-object-allocator, design *M*): the moved MIR, as `pipeline build` makes it,
    # must pass the validator (the mutants above run on it too).
    if sr 300 "$OUT/pipeline" $TFLAG --moves verify "$o.cir" > "$o.mv" 2>&1; then echo "moves valid" >> "$r"
    else echo "moves invalid $(grep -v '^[0-9]* functions, valid$' "$o.mv" | head -1 | cut -c1-240)" >> "$r"; fi
    # The borrow pass after it, as a build makes both.
    if sr 300 "$OUT/pipeline" $TFLAG --moves --borrows verify "$o.cir" > "$o.bv" 2>&1; then echo "borrows valid" >> "$r"
    else echo "borrows invalid $(grep -v '^[0-9]* functions, valid$' "$o.bv" | head -1 | cut -c1-240)" >> "$r"; fi
    # The regions after them, as a build makes all three.
    if sr 300 "$OUT/pipeline" $TFLAG --moves --borrows --regions verify "$o.cir" > "$o.gv" 2>&1; then echo "regions valid" >> "$r"
    else echo "regions invalid $(grep -v '^[0-9]* functions, valid$' "$o.gv" | head -1 | cut -c1-240)" >> "$r"; fi
    sed -nE 's/^kind ([0-9]+): ([0-9]+) made, ([0-9]+) caught: (.*)$/kind \1 \2 \3 \4/p' "$o.mut" >> "$r"
    if s=$(grep -E "^[0-9]+ mutants, [0-9]+ caught$" "$o.mut"); then
        m=${s%% mutants*}; k=${s##*, }; k=${k%% caught}
        echo "mut $m $k" >> "$r"
    fi
    if sr 300 "$OUT/pipeline" $TFLAG $SEED mir "$o.cir" > "$o.got" 2> "$o.err" && cmp -s "$o.got" "$o.want"; then
        echo "mir agree" >> "$r"
    elif [ -s "$o.err" ]; then
        echo "mir differ $(head -1 "$o.err")" >> "$r"
    else
        echo "mir differ $(diff "$o.want" "$o.got" | head -3 | cut -c1-240 | tr '\n' ' ')" >> "$r"
    fi
    # LIR's tables (task 6.1, 6.2): `nazm lir` with each unit's instruction text taken out
    # (`tables.py`, which re-serialises byte for byte); then the instruction text (6.3) against
    # `nazm lir --ops`; then the whole document, text and digests included.
    if ! "$NAZM" lir $TFLAG "$f" > "$o.lwant0" 2>/dev/null; then echo "noir" >> "$r"; return; fi
    python3 toolchain/pipeline/tests/tables.py < "$o.lwant0" > "$o.lwant"
    "$NAZM" lir $TFLAG --ops "$f" > "$o.owant" 2>/dev/null
    if sr 300 "$OUT/pipeline" $TFLAG $SEED ops "$o.cir" > "$o.ogot" 2> "$o.oerr" && cmp -s "$o.ogot" "$o.owant"; then
        echo "ops agree" >> "$r"
        if sr 300 "$OUT/pipeline" $TFLAG $SEED lir "$o.cir" > "$o.fgot" 2>/dev/null && cmp -s "$o.fgot" "$o.lwant0"; then
            echo "doc agree" >> "$r"
        else
            echo "doc differ" >> "$r"
        fi
        # Debug information (task 4.1): the text with its positions, the variables a debugger
        # shows and the files the positions name, against `nazm lir --ops --debug`.
        "$NAZM" lir $TFLAG --ops --debug "$f" > "$o.dwant" 2>/dev/null
        if sr 300 "$OUT/pipeline" $TFLAG $SEED ops-debug "$o.cir" > "$o.dgot" 2> "$o.derr" && cmp -s "$o.dgot" "$o.dwant"; then
            echo "dbg agree" >> "$r"
        else
            echo "dbg differ $(head -1 "$o.derr") $(cmp "$o.dwant" "$o.dgot" 2>&1 | head -1 | sed "s/.* differ: //")" >> "$r"
        fi
    elif [ -s "$o.oerr" ]; then
        echo "ops stop $(head -1 "$o.oerr")" >> "$r"
    else
        # Text that differs with no stop: a wrong agreement in the making — always shown.
        echo "ops wrong $(cmp "$o.owant" "$o.ogot" 2>&1 | head -1 | sed "s/.* differ: //")" >> "$r"
    fi
    # The runtime's units (task 4.1's runtime generator): `pipeline runtime` against the units
    # `nazm build --emit-ir` wrote beside the program's, by default and with a stack size and a
    # heap limit (`units.py`); an input `nazm build` refuses is counted apart.
    rm -rf "$o".bin*
    # A target this host does not link (Windows, WASI): its objects for its own toolchain, IR beside.
    case "$TARGET" in x86_64-pc-windows-gnu|wasm32-wasip1) xflag="--objects $o.bin.objects" ;; *) xflag="" ;; esac
    if NAZM_CACHE_DIR="$OUT/cache" "$NAZM" build $TFLAG $xflag --emit-ir "$f" -o "$o.bin" > /dev/null 2>&1; then
        # Every unit the build compiled, keyed here from its bytes, must be in the store under
        # that key, and the entry written again must be the one found, byte for byte.
        rm -rf "$o.scratch"
        # A freestanding build (WASI) files nothing in the object store: there is nothing to look up.
        if [ "$TARGET" != wasm32-wasip1 ]; then
            if sr 300 "$OUT/pipeline" objects "$OUT/cache" "$o.scratch" $TC "$o".bin.*.ll > "$o.objs" 2>&1; then
                echo "obj agree $(wc -l < "$o.objs" | tr -d ' ')" >> "$r"
            else
                echo "obj differ $(grep -v ' hit [0-9a-f]*$' "$o.objs" | head -1 | sed "s|$OUT/cmp/||")" >> "$r"
            fi
        fi
        rm -rf "$o.scratch"
        # WASI: the program's units as LLVM text against the seed's IR, byte for byte (W1), and the
        # runtime's units (W2); without the unroll hints (`unroll.nz`), which the seed has not got.
        if [ "$TARGET" = wasm32-wasip1 ]; then
            rm -rf "$o.ll"; mkdir -p "$o.ll/rt"
            if sr 300 "$OUT/pipeline" $TFLAG --llvm --no-moves --no-borrows --no-regions --no-niche --no-unroll-hints --no-range-hoist $SEED build "$o.cir" "$o.ll" - - > /dev/null 2> "$o.llerr"; then
                v=agree; n=0
                for u in "$o.ll"/*.ll; do
                    n=$((n + 1))
                    want="$o.bin.$(basename "$u")"
                    if ! cmp -s "$u" "$want"; then v="differ $(basename "$u"): $(cmp "$want" "$u" 2>&1 | head -1 | sed "s/.* differ: //")"; break; fi
                done
                [ "$v" = agree ] && [ "$n" -eq 0 ] && v="differ no units"
                [ "$v" = agree ] && v="agree $n"
            else
                v="differ $(head -1 "$o.llerr")"
            fi
            echo "llvm $v" >> "$r"
            rm -rf "$o.ll"
            if sr 300 "$OUT/pipeline" $TFLAG $SEED runtime "$o.cir" > "$o.rgot" 2> "$o.rerr"; then
                v=$(python3 toolchain/pipeline/tests/units.py "$o.rgot" "$o.bin")
            else
                v="differ $(head -1 "$o.rerr")"
            fi
            echo "rt $v" >> "$r"
        else
            if sr 300 "$OUT/pipeline" $TFLAG $SEED runtime "$o.cir" > "$o.rgot" 2> "$o.rerr"; then
                v=$(python3 toolchain/pipeline/tests/units.py "$o.rgot" "$o.bin")
            else
                v="differ $(head -1 "$o.rerr")"
            fi
            if [ "$v" = agree ]; then
                rm -rf "$o".bin*
                if NAZM_CACHE_DIR="$OUT/cache" "$NAZM" build $TFLAG $xflag --emit-ir --stack-size 1048576 --heap-limit 268435456 "$f" -o "$o.bin" > /dev/null 2>&1 \
                    && sr 300 "$OUT/pipeline" $TFLAG $SEED runtime "$o.cir" 1048576 268435456 > "$o.rgot" 2> "$o.rerr"; then
                    v=$(python3 toolchain/pipeline/tests/units.py "$o.rgot" "$o.bin")
                    [ "$v" = agree ] || v="$v (with a stack size and a heap limit)"
                fi
            fi
            echo "rt $v" >> "$r"
        fi
        rm -rf "$o".bin*
    else
        echo "rt nobuild" >> "$r"
    fi
    if sr 300 "$OUT/pipeline" $TFLAG $SEED tables "$o.cir" > "$o.lgot" 2> "$o.lerr" && cmp -s "$o.lgot" "$o.lwant"; then
        echo "tables agree" >> "$r"
    elif [ -s "$o.lerr" ]; then
        echo "tables differ $(head -1 "$o.lerr")" >> "$r"
    else
        echo "tables differ $(cmp "$o.lwant" "$o.lgot" 2>&1 | head -1 | sed "s/.* differ: //")" >> "$r"
    fi
}
export -f one
export NAZM OUT TC TARGET TFLAG SEED STAGE_RUN STAGE_MODE STAGE_XTASK STAGE_PEAKS
tr '\n' '\0' < "$OUT/inputs" | xargs -0 -n 1 -P "$JOBS" bash -c 'one "$0"'

# The summary over a set of inputs (`base` leaves out the front end's test programs).
summary() {
    label=$1; filter=$2; details=$3
    while IFS= read -r f; do
        case "$f" in toolchain/frontend-tests/*) [ "$filter" = base ] && continue ;; esac
        o="$OUT/cmp/$(echo "$f" | tr '/' '_')"
        sed "s|^|$f	|" "$o.res"
    done < "$OUT/inputs" > "$OUT/results.$label"
    awk -F'\t' -v label="$label" -v verbose="$VERBOSE" -v details="$details" '
        { split($2, w, " "); k = w[1]; v = w[2]; rest = $2; sub(/^[^ ]+ [^ ]+ ?/, "", rest) }
        k == "skip" { skipped++ }
        k == "noir" { lskipped++ }
        k == "note" { if (details) print $2 }
        k == "mut" { made += w[2]; caught += w[3] }
        k == "kind" { n = w[2] + 0; if (n + 1 > kinds) kinds = n + 1; kmade[n] += w[3]; kcaught[n] += w[4]; t = $2; sub(/^kind [0-9]+ [0-9]+ [0-9]+ /, "", t); kname[n] = t }
        k == "borrows" { if (v == "valid") bvalid++; else { binvalid++; if (details) print "borrowed MIR invalid: " $1 ": " rest } }
        k == "regions" { if (v == "valid") gvalid++; else { ginvalid++; if (details) print "MIR with regions invalid: " $1 ": " rest } }
        k == "moves" { if (v == "valid") mvalid++; else { minvalid++; if (details) print "moved MIR invalid: " $1 ": " rest } }
        k == "mir" { if (v == "agree") magree++; else { mdiffer++; if (details) print "differ: " $1 ": " rest } }
        k == "tables" { if (v == "agree") lagree++; else { ldiffer++; if (details) print "lir differ: " $1 ": " rest } }
        k == "ops" {
            if (v == "agree") oagree++
            else if (v == "wrong") { owrong++; if (details) print "ops WRONG TEXT: " $1 ": " rest }
            else { ostop++; if (verbose && details) print "ops stop: " $1 ": " rest }
        }
        k == "doc" { if (v == "agree") fagree++; else { fdiffer++; if (details) print "lir document differ: " $1 } }
        k == "dbg" { if (v == "agree") dagree++; else { ddiffer++; if (details) print "lir ops --debug differ: " $1 ": " rest } }
        k == "obj" { if (v == "agree") { oba++; obu += w[3] } else { obd++; if (details) print "object cache differ: " $1 ": " rest } }
        k == "llvm" { if (v == "agree") { llagree++; llunits += w[3] } else { lldiffer++; if (details) print "llvm units differ: " $1 ": " rest } }
        k == "rt" {
            if (v == "agree") ragree++
            else if (v == "nobuild") rnobuild++
            else { rdiffer++; if (details) print "runtime differ: " $1 ": " rest }
        }
        END {
            printf "[%s] validator: %d mutants, %d caught, %d missed\n", label, made, caught, made - caught
            if (details) for (i = 0; i < kinds; i++) printf "[%s]   kind %d, %s: %d made, %d caught%s\n", label, i, kname[i], kmade[i], kcaught[i], kmade[i] ? "" : " (made NOWHERE: unexecuted)"
            printf "[%s] moves: %d inputs whose moved MIR is valid, %d invalid\n", label, mvalid, minvalid
            printf "[%s] borrows: %d inputs whose borrowed MIR is valid, %d invalid\n", label, bvalid, binvalid
            printf "[%s] regions: %d inputs whose MIR with regions is valid, %d invalid\n", label, gvalid, ginvalid
            printf "[%s] mir: %d agree, %d differ (%d inputs without Core IR or MIR)\n", label, magree, mdiffer, skipped
            printf "[%s] lir tables: %d agree, %d differ (%d inputs with MIR but no LIR)\n", label, lagree, ldiffer, lskipped
            printf "[%s] lir ops: %d agree, %d differ (%d stops naming an unported construct, %d different text; the whole document: %d agree, %d differ)\n", label, oagree, ostop + owrong, ostop, owrong, fagree, fdiffer
            printf "[%s] lir ops --debug: %d agree, %d differ\n", label, dagree, ddiffer
            printf "[%s] runtime units: %d agree, %d differ (%d inputs with LIR that nazm build refuses)\n", label, ragree, rdiffer, rnobuild
            if (llagree + lldiffer > 0) printf "[%s] program units as LLVM text: %d inputs agree (%d units), %d differ\n", label, llagree, llunits, lldiffer
            printf "[%s] object cache: %d inputs agree (%d units found under the key computed here), %d differ\n", label, oba, obu, obd
        }' "$OUT/results.$label"
}
# The details once: with the full set's summary when there is one, else with the base set's.
if grep -q '^toolchain/frontend-tests/' "$OUT/inputs"; then
    summary base base 0
    summary full full 1
else
    summary base base 1
fi

# Growth (performance leadership 7.4): a module's LIR costs work in proportion to its size — it
# was quadratic while `line_col` scanned the source from its first byte for every position.
python3 bench/complexity/growth.py "pipeline lir" lines 1000 10 core "$NAZM" "$OUT/growth" -- "$OUT/pipeline" lir "{in}"

# The runtime's digest, which every object key carries, against the one `nazm build` records, and
# the store's reader against the ways an entry can be broken.
printf 'fn main(out: OutCap) -> Int {\n    print("x");\n    0\n}\n' > "$OUT/digest.nz"
NAZM_CACHE_DIR="$OUT/cache" "$NAZM" build "$OUT/digest.nz" -o "$OUT/digest" --provenance "$OUT/digest.json" > /dev/null 2>&1
want=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["runtime"]["digest"])' "$OUT/digest.json")
got="blake3:$(sr 300 "$OUT/pipeline" --seed-runtime runtime-digest)"
if [ "$want" = "$got" ]; then echo "runtime digest (the seed's runtime): agree"; else echo "runtime digest (the seed's runtime): differ ($got, nazm build records $want)"; fi
entry=$(find "$OUT/cache/native" -name '*.nzo' | head -1)
sr 300 "$OUT/pipeline" entry-check "$OUT/cache" "$(basename "$entry" .nzo)" > "$OUT/entry-check"
if cmp -s "$OUT/entry-check" - <<'EOF'
whole: accepted
no header line: not a `nazm.object/1` entry: it has no header line
not JSON: not a `nazm.object/1` entry: expected a key at byte 1
another schema: entry schema `nazm.object/2` is not `nazm.object/1`
a key not in canonical form: `key` is not in canonical form
a tool not its own: its recorded inputs do not produce the key it is filed under
an object one byte longer: the object is not the length it claims
an object byte changed: the object is not the one its digest describes
asked for another key: it is an entry for something else
EOF
then echo "store reader: 9 of 9 cases read as expected (each break refused, by the check Rust makes first)"; else echo "store reader: differs from the expected"; cat "$OUT/entry-check"; fi

# What is the toolchain's own (the header): its runtime identity, and each box program's LIR text and
# runtime units, by default, with a stack size and a heap limit, and for WASI, as SHA-256 digests of
# the pipeline's output (`tests/expected.txt`, for the host's default target only).
EXPECTED=toolchain/pipeline/tests/expected.txt
: > "$OUT/expected.got"
echo "runtime-abi $(sr 300 "$OUT/pipeline" runtime-abi)" >> "$OUT/expected.got"
for f in toolchain/codegen/tests/programs/boxes.nz toolchain/codegen/tests/programs/boxes_tasks.nz bench/compare/nazm/bintrees.nz; do
    o="$OUT/cmp/own_$(basename "$f" .nz)"
    "$NAZM" core-ir --json --with-sources "$f" > "$o.cir" 2> /dev/null
    for kind in ops runtime runtime-limited runtime-wasi; do
        case $kind in
            ops) sr 300 "$OUT/pipeline" ops "$o.cir" > "$o.$kind" 2>&1 ;;
            runtime) sr 300 "$OUT/pipeline" runtime "$o.cir" > "$o.$kind" 2>&1 ;;
            runtime-limited) sr 300 "$OUT/pipeline" runtime "$o.cir" 1048576 268435456 > "$o.$kind" 2>&1 ;;
            # WASI's units (`wasm-toolchain` W2): the box unit, and the stack check that defines
            # `nz.stack_limit` (D3), are the toolchain's.
            runtime-wasi) sr 300 "$OUT/pipeline" --target wasm32-wasip1 runtime "$o.cir" > "$o.$kind" 2>&1 ;;
        esac
        st=$?
        if [ "$st" -ne 0 ]; then v="status $st: $(head -c 200 "$o.$kind" | tr '\n' ' ')"
        else v=$(python3 -c 'import hashlib,sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$o.$kind"); fi
        echo "$f $kind $v" >> "$OUT/expected.got"
    done
done
# The borrow pass's own programs: for each function, which reads of a payload or a box are borrows.
for f in toolchain/codegen/tests/programs/borrows.nz toolchain/codegen/tests/programs/fail_borrows.nz toolchain/codegen/tests/programs/fail_borrows_task.nz bench/compare/nazm/bintrees.nz; do
    o="$OUT/cmp/own_$(basename "$f" .nz)"
    "$NAZM" core-ir --json --with-sources "$f" > "$o.cir" 2> /dev/null
    sr 300 "$OUT/pipeline" --moves --borrows mir "$o.cir" > "$o.bmir" 2>&1
    python3 toolchain/pipeline/tests/borrowed.py < "$o.bmir" | sed "s|^|$f reads |" >> "$OUT/expected.got"
done
# The regions': what is decided for each function and call, and why, and the units of a program with one.
for f in toolchain/codegen/tests/programs/regions.nz toolchain/codegen/tests/programs/regions_tasks.nz toolchain/codegen/tests/programs/fail_regions.nz toolchain/codegen/tests/programs/fail_regions_task.nz bench/compare/nazm/bintrees.nz; do
    o="$OUT/cmp/own_$(basename "$f" .nz)"
    "$NAZM" core-ir --json --with-sources "$f" > "$o.cir" 2> /dev/null
    sr 300 "$OUT/pipeline" regions "$o.cir" 2>&1 | sed "s|^|$f regions: |" >> "$OUT/expected.got"
done
f=toolchain/codegen/tests/programs/regions.nz; o="$OUT/cmp/own_regions"
for kind in ops runtime runtime-limited runtime-wasi; do
    a=(--moves --borrows --regions "${kind%%-*}" "$o.cir")
    case $kind in
        runtime-limited) a+=(1048576 268435456) ;;
        runtime-wasi) a=(--target wasm32-wasip1 "${a[@]}") ;;
    esac
    if sr 300 "$OUT/pipeline" "${a[@]}" > "$o.$kind" 2>&1; then v=$(python3 -c 'import hashlib,sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$o.$kind")
    else v="failed: $(head -c 200 "$o.$kind" | tr '\n' ' ')"; fi
    echo "$f $kind $v" >> "$OUT/expected.got"
done
# The enums without a tag (design *H*): the layouts and the text of their programs, natively and for WASI, whose
# handles are 4 bytes. The `ops` and the units above keep the tag, as every printing mode does without `--niche`.
for f in toolchain/codegen/tests/programs/niches.nz toolchain/codegen/tests/programs/niches_tasks.nz toolchain/codegen/tests/programs/fail_niches.nz bench/compare/nazm/bintrees.nz; do
    o="$OUT/cmp/own_$(basename "$f" .nz)"
    "$NAZM" core-ir --json --with-sources "$f" > "$o.cir" 2> /dev/null
    for kind in niche niche-wasi; do
        a=(--niche lir "$o.cir"); [ $kind = niche ] || a=(--target wasm32-wasip1 "${a[@]}")
        if sr 300 "$OUT/pipeline" "${a[@]}" > "$o.$kind" 2>&1; then v=$(python3 -c 'import hashlib,sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$o.$kind")
        else v="failed: $(head -c 200 "$o.$kind" | tr '\n' ' ')"; fi
        echo "$f $kind $v" >> "$OUT/expected.got"
    done
done
if [ -n "$TARGET" ]; then
    echo "the toolchain's own (tests/expected.txt): unexecuted for TARGET=$TARGET (held for the host's default target)"
elif [ "${EXPECT:-}" = write ]; then
    cp "$OUT/expected.got" "$EXPECTED"
    echo "the toolchain's own (tests/expected.txt): written, $(wc -l < "$EXPECTED" | tr -d ' ') lines"
else
    n=$(wc -l < "$OUT/expected.got" | tr -d ' ')
    d=$(diff "$EXPECTED" "$OUT/expected.got" | grep -c '^>')
    if cmp -s "$EXPECTED" "$OUT/expected.got"; then
        echo "the toolchain's own (tests/expected.txt): $n of $n agree (the runtime identity, each box program's text and runtime units, the borrowed reads, the regions and the enums without a tag)"
    else
        echo "the toolchain's own (tests/expected.txt): $d of $n differ"
        diff "$EXPECTED" "$OUT/expected.got" | grep '^>' | sed 's/^> /  now: /'
    fi
fi
