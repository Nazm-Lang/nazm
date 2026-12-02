#!/bin/bash
# The runtime ABI revision the toolchain written in Nazm prints (small-object-allocator, task 5.2). The
# toolchain's revision is its own (`rb_abi_revision`, `toolchain/pipeline/rtbox.nz`): the frozen Rust seed
# prints its 51, so the two answers that carry it cannot be compared with the seed's as inspect.sh and
# run.sh compare the rest; they are held to the toolchain's own revision here, as linux-build.sh holds the
# Linux answers. inspect.sh and run.sh re-point the reference's member to this revision and compare every
# other byte.
#
#     toolchain/commands/tests/runtime-abi.sh BIN WORK
#
# BIN holds a Nazm-built `nazm`, `pl` (its pipeline) and `cg` (its code generator), the names
# toolchain/selfbuild/programs.txt gives them; WORK is a new directory. Runs where those programs may run:
# the self-builds run it on their last stage, inside the contained runner.
#
# The cases:
#   pipeline  `pl runtime-abi` names the revision: the identity every object key and runtime digest carries
#   inspect   `nazm inspect hello.nz`: `toolchain.runtime_abi` is the revision
#   reload    `nazm reload-check a.nz b.nz`: `runtime_abi` is the revision, the rest of the line as before
#
# Prints `runtime-abi: ok CASE` or `runtime-abi: FAILED CASE: why` for each, then
# `runtime-abi: N passed, M failed`; exit 0 only when none failed.
set -u
[ $# -eq 2 ] || { printf 'usage: %s BIN WORK\n' "$0" >&2; exit 2; }
bin=$1 work=$2
root=$(CDPATH= cd -- "$(dirname -- "$0")/../../.." && pwd)
for p in nazm pl cg; do [ -x "$bin/$p" ] || { echo "runtime-abi: $bin/$p is missing" >&2; exit 2; }; done
want=$(sed -n 's/^pub fn rb_abi_revision() -> Int ! {} { \([0-9]*\) }$/\1/p' "$root/toolchain/pipeline/rtbox.nz")
[ -n "$want" ] || { echo "runtime-abi: no rb_abi_revision in toolchain/pipeline/rtbox.nz" >&2; exit 2; }
mkdir -p "$work" && work=$(CDPATH= cd -- "$work" && pwd)
printf 'fn add(a: Int, b: Int) -> Int {\n    a + b\n}\nfn main() -> Int { add(2, 2) }\n' > "$work/a.nz"
printf 'fn add(a: Int, b: Int) -> Int {\n    b + a\n}\nfn main() -> Int { add(2, 2) }\n' > "$work/b.nz"

passed=0 failed=0
ok() { passed=$((passed + 1)); printf 'runtime-abi: ok %s\n' "$1"; }
no() { failed=$((failed + 1)); printf 'runtime-abi: FAILED %s: %s\n' "$1" "$2"; }
# `nz CASE ARGS...`: the Nazm `nazm` in WORK; CASE.out, CASE.err, and the status in $st.
nz() {
    c=$1; shift
    (cd "$work" && NAZM_LIBRARY="$root/library" NAZM_PIPELINE="$bin/pl" NAZM_NZCG="$bin/cg" \
        timeout 300 "$bin/nazm" "$@" > "$work/$c.out" 2> "$work/$c.err" < /dev/null)
    st=$?
}
err() { tr '\n' ' ' < "$work/$1.err" | head -c 400; }
member() { python3 -c 'import json,sys; v=json.load(open(sys.argv[1])); [v := v[k] for k in sys.argv[2:]]; print(v)' "$@" 2> /dev/null; }

# pipeline
got=$(cd "$work" && timeout 300 "$bin/pl" runtime-abi 2> "$work/pipeline.err" < /dev/null); st=$?
if [ "$st" -eq 0 ] && [ "${got%% *}" = "$want" ]; then ok "pipeline ($want)"; else no pipeline "status $st, printed '$got': $(err pipeline)"; fi

# inspect
nz inspect inspect a.nz
got=$(member "$work/inspect.out" toolchain runtime_abi)
if [ "$st" -eq 0 ] && [ "$got" = "$want" ]; then ok "inspect ($want)"; else no inspect "status $st, toolchain.runtime_abi '$got': $(err inspect)"; fi

# reload
nz reload reload-check a.nz b.nz
line="{\"schema\":\"nazm.reload-check/1\",\"runtime_abi\":$want,\"outcome\":\"reloadable\",\"changes\":[{\"name\":\"add\",\"verdict\":\"reloadable\",\"why\":\"its body changed and its signature did not\"}]}"
if [ "$st" -eq 0 ] && [ "$(cat "$work/reload.out")" = "$line" ]; then ok "reload ($want)"; else no reload "status $st, printed '$(head -c 300 "$work/reload.out")': $(err reload)"; fi

printf 'runtime-abi: %s passed, %s failed\n' "$passed" "$failed"
[ "$failed" -eq 0 ]
