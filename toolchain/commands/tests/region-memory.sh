#!/bin/bash
# The memory of a program whose regions are larger than what a thread keeps elsewhere, on macOS
# (region-allocation, task 2.10c).
#
#     toolchain/commands/tests/region-memory.sh BIN WORK
#
# BIN holds a Nazm-built `nazm`, `pl` (its pipeline) and `cg` (its code generator); WORK is a new directory.
# macOS's `free` leaves the pages of a freed chunk with the process, and its `malloc` often does not give
# them out again, so a region's chunks given back to it were held twice. The program makes and drops lists
# of up to 1,000,000 boxes, one at a time, and is built with regions and with `--no-regions`: the largest
# peak of five runs with them must be under the smallest of five without.
#
# Prints both peaks and `region-memory: ok` or `region-memory: FAILED: why`; exit 0 only when ok. Elsewhere
# than on macOS: `region-memory: skipped`, exit 0.
set -u
[ $# -eq 2 ] || { printf 'usage: %s BIN WORK\n' "$0" >&2; exit 2; }
[ "$(uname -s)" = Darwin ] || { echo "region-memory: skipped (macOS only)"; exit 0; }
bin=$1 work=$2
root=$(CDPATH= cd -- "$(dirname -- "$0")/../../.." && pwd)
for p in nazm pl cg; do [ -x "$bin/$p" ] || { echo "region-memory: $bin/$p is missing" >&2; exit 2; }; done
mkdir -p "$work"
fail() { echo "region-memory: FAILED: $1"; exit 1; }
cat > "$work/lists.nz" <<'NZ'
enum List { Nil, Cons(head: Int, tail: Box[List]) }

fn upto(n: Int) -> List {
    let mut l = List.Nil
    for i in 0..n { l = List.Cons(head: i, tail: box_new(l)) }
    l
}

fn total(l: List) -> Int {
    let mut at = l
    let mut sum = 0
    while true {
        match at {
            List.Nil => { break },
            List.Cons(head: h, tail: t) => {
                sum += h
                at = box_get(t)
            },
        }
    }
    sum
}

fn main(io: IoCap) {
    let mut sum = 0
    for i in 0..40 { sum += total(upto(25000 * (1 + i * 7 % 40))) }
    println(f"{sum}")
}
NZ
# `peak NAME FLAG...`: the program built with FLAG..., and the smallest and the largest peak of its runs, in KiB.
peak() {
    name=$1; shift
    NAZM_LIBRARY="$root/library" NAZM_PIPELINE="$bin/pl" NAZM_NZCG="$bin/cg" \
        "$bin/nazm" build --no-cache "$@" "$work/lists.nz" -o "$work/$name" > "$work/$name.build" 2>&1 < /dev/null \
        || fail "the program did not build ($name): $(head -c 400 "$work/$name.build")"
    low= high=
    for _ in 1 2 3 4 5; do
        /usr/bin/time -l "$work/$name" > "$work/$name.out" 2> "$work/$name.time" || fail "the program did not run ($name)"
        k=$(($(awk '/maximum resident/ { print $1 }' "$work/$name.time") / 1024))
        [ -n "$low" ] && [ "$low" -le "$k" ] || low=$k
        [ -n "$high" ] && [ "$high" -ge "$k" ] || high=$k
    done
}
peak without --no-regions; without=$low
peak with; with=$high
cmp -s "$work/with.out" "$work/without.out" || fail "the two builds print different sums"
cmp -s "$work/with" "$work/without" && fail "the two builds are the same program: it has no region"
echo "region-memory: at most $with KiB with regions, at least $without KiB without"
[ "$with" -lt "$without" ] || fail "regions raise the peak"
echo "region-memory: ok"
