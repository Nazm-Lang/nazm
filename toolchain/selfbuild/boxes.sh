#!/bin/bash
# The box programs without a heap limit, and the memory report (small-object-allocator, task 2.2), the
# borrowed reads' programs, the regions' and the untagged enums' among them (region-allocation, designs *P1*,
# *R1* and *H*).
#
#     toolchain/selfbuild/boxes.sh ROOT SEED STAGE OUT -- FLAG...   (inside the contained runner)
#
# The self-build's corpus builds every program under a heap limit, where a box's block is the counted
# heap's. Without one, a box is the small object allocator's (`toolchain/pipeline/rtbox.nz`). Each
# program below is built by the seed (SEED, `nazm build --no-cache`) and by the stage's builder
# (STAGE/nazm with STAGE/pl and STAGE/cg, given FLAG... — the self-build's backend, target and release
# configuration), once under a 256 MiB heap limit and once without one, and every build is run with
# `NAZM_MEMORY_REPORT=1`: standard output, standard error (the report among it) and the exit status
# must agree with the seed's build byte for byte. Prints `boxes: N agree, M disagree`; exits 1 on any
# disagreement or failed build.
set -u
root=$1; seed=$2; stage=$3; out=$4; shift 4
[ "${1:-}" = "--" ] && shift
. "$root/toolchain/lib/stage.sh"
stage_init "$root" contained
mkdir -p "$out"
agree=0; disagree=0
for rel in toolchain/codegen/tests/programs/boxes.nz toolchain/codegen/tests/programs/boxes_tasks.nz \
    toolchain/codegen/tests/programs/borrows.nz toolchain/codegen/tests/programs/fail_borrows.nz \
    toolchain/codegen/tests/programs/fail_borrows_task.nz toolchain/codegen/tests/programs/regions.nz \
    toolchain/codegen/tests/programs/regions_tasks.nz toolchain/codegen/tests/programs/fail_regions.nz \
    toolchain/codegen/tests/programs/fail_regions_task.nz toolchain/codegen/tests/programs/niches.nz \
    toolchain/codegen/tests/programs/niches_tasks.nz toolchain/codegen/tests/programs/fail_niches.nz \
    toolchain/codegen/tests/programs/fail_niches_task.nz bench/compare/nazm/bintrees.nz; do
    n=$(basename "$rel" .nz)
    for lim in limit free; do
        hl=(); [ "$lim" = limit ] && hl=(--heap-limit 256M)
        d="$out/$n.$lim"
        if ! "$seed" build --no-cache ${hl[@]+"${hl[@]}"} "$root/$rel" -o "$d.ref" > "$d.ref.build" 2>&1 < /dev/null; then
            echo "  boxes: the seed did not build $rel ($lim): $(head -c 300 "$d.ref.build")"; disagree=$((disagree + 1)); continue
        fi
        if ! NAZM_LIBRARY="$root/library" NAZM_PIPELINE="$stage/pl" NAZM_NZCG="$stage/cg" \
            "$stage/nazm" build "$@" ${hl[@]+"${hl[@]}"} "$root/$rel" -o "$d" > "$d.build" 2>&1 < /dev/null; then
            echo "  boxes: the stage did not build $rel ($lim): $(tail -c 600 "$d.build")"; disagree=$((disagree + 1)); continue
        fi
        for x in .ref ""; do
            (NAZM_MEMORY_REPORT=1 timeout 300 "$d$x" > "$d$x.stdout" 2> "$d$x.stderr" < /dev/null; echo $? > "$d$x.status")
        done
        if cmp -s "$d.ref.stdout" "$d.stdout" && cmp -s "$d.ref.stderr" "$d.stderr" && cmp -s "$d.ref.status" "$d.status"; then
            agree=$((agree + 1))
        else
            disagree=$((disagree + 1))
            echo "  boxes: $rel ($lim) disagrees with the seed's build (status $(cat "$d.ref.status") vs $(cat "$d.status"))"
            for x in stdout stderr; do
                cmp -s "$d.ref.$x" "$d.$x" || echo "    $x: $(diff "$d.ref.$x" "$d.$x" | head -6 | cut -c1-200)"
            done
        fi
    done
done
echo "boxes: $agree agree, $disagree disagree (with and without a heap limit, memory report on)"
[ "$disagree" -eq 0 ]
