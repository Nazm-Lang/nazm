#!/bin/bash
# The precompiled runtime units of `nazm build` (`openspec/changes/precompiled-runtime/`, task 4):
# what a build does with the shared units the toolchain ships, and with units it must not use.
#
#     toolchain/commands/tests/precompiled.sh BIN WORK
#
# BIN holds a Nazm-built `nazm`, `pl` (its pipeline) and `cg` (its code generator) for this host, the
# names toolchain/selfbuild/programs.txt gives them; WORK is a new directory. Runs on Linux only
# (as linux-build.sh does: a Nazm-built program runs in the contained runner), with NAZM_CONTAINED
# unset as a user's shell has it. toolchain/selfbuild/linux-selfbuild.sh runs it on its last stage.
#
# The cases, each `build --opt-level 2` of a program, the user cache and the project store fresh per build:
#   fresh     NAZM_PRECOMPILED empty: every unit compiled by clang (the reference executable)
#   make      NAZM_PRECOMPILE_TO=STORE with --no-cache: the shared units filed under the shipped identity
#   shipped   NAZM_PRECOMPILED=STORE: byte-identical to `fresh`, runs the same, and fewer units compiled
#   stale     one entry's object changed by a byte: the build refuses it (rejected 1), compiles the unit,
#             and still writes `fresh`'s bytes
#   level     the store of --opt-level 2 offered to a --opt-level 0 build: no unit used (compiled as without a store)
#   services  a program with tasks and channels, whose runtime unit the store does not hold: that unit is
#             compiled, the executable is the fresh one's
#   missing   NAZM_PRECOMPILED names no directory: as `fresh`
#   off       `--no-cache` with a store: nothing is reused, as `--no-cache` says
#
# Prints `precompiled: ok CASE` or `precompiled: FAILED CASE: why` for each, then
# `precompiled: N passed, M failed`; exit 0 only when none failed.
set -u
[ $# -eq 2 ] || { printf 'usage: %s BIN WORK\n' "$0" >&2; exit 2; }
bin=$1 work=$2
root=$(CDPATH= cd -- "$(dirname -- "$0")/../../.." && pwd)
[ "$(uname -s)" = Linux ] || { echo "precompiled: refused: this is the Linux test of the precompiled units" >&2; exit 2; }
for p in nazm pl cg; do [ -x "$bin/$p" ] || { echo "precompiled: $bin/$p is missing" >&2; exit 2; }; done
mkdir -p "$work" && work=$(CDPATH= cd -- "$work" && pwd)
printf 'fn main() {\n    println("Hello from Nazm, precompiled")\n}\n' > "$work/hello.nz"
cp "$root/tests/compat/v1/run/tasks.nz" "$work/tasks.nz"
store="$work/store"

passed=0 failed=0
ok() { passed=$((passed + 1)); printf 'precompiled: ok %s\n' "$1"; }
no() { failed=$((failed + 1)); printf 'precompiled: FAILED %s: %s\n' "$1" "$2"; }

# `nz CASE PRECOMPILED [ENV=VALUE...] -- ARGS...`: the Nazm `nazm` in a fresh directory of its own (so no
# project store is shared), a fresh user cache, NAZM_PRECOMPILED as given; CASE.out, CASE.err, status in $st.
nz() {
    c=$1 pre=$2; shift 2
    extra=()
    while [ "$1" != -- ]; do extra+=("$1"); shift; done
    shift
    rm -rf "$work/dir-$c"; mkdir -p "$work/dir-$c" "$work/cache-$c"
    cp "$work/hello.nz" "$work/tasks.nz" "$work/dir-$c/"
    (cd "$work/dir-$c" && env -u NAZM_CONTAINED NAZM_LIBRARY="$root/library" NAZM_PIPELINE="$bin/pl" NAZM_NZCG="$bin/cg" \
        NAZM_USER_CACHE_DIR="$work/cache-$c" NAZM_PRECOMPILED="$pre" "${extra[@]}" \
        timeout 900 "$bin/nazm" "$@" > "$work/$c.out" 2> "$work/$c.err" < /dev/null)
    st=$?
}
err() { tr '\n' ' ' < "$work/$1.err" | head -c 400; }
# `count CASE KEY`: a number of the case's `nazm.build-report/1` native object (units, compiled, reused, rejected, stored).
count() {
    sed -n 's/.*"native":{"units":\([0-9]*\),"compiled":\([0-9]*\),"reused":\([0-9]*\),"rejected":\([0-9]*\),"stored":\([0-9]*\),.*/\1 \2 \3 \4 \5/p' "$work/$1.out" \
        | head -1 | awk -v k="$2" 'BEGIN { n["units"] = 1; n["compiled"] = 2; n["reused"] = 3; n["rejected"] = 4; n["stored"] = 5 } { print $(n[k]) }'
}
exe() { printf '%s/dir-%s/%s' "$work" "$1" "$2"; }
runs() { # EXE EXPECTED
    got=$(timeout 60 "$1" < /dev/null 2> /dev/null); s=$?
    [ "$s" -eq 0 ] && [ "$got" = "$2" ] || echo "it ran with status $s and printed '$(printf '%s' "$got" | head -c 200)'"
}
hello='Hello from Nazm, precompiled'

# fresh
nz fresh "" -- build --build-report --opt-level 2 hello.nz -o hello
if [ "$st" -ne 0 ]; then no fresh "status $st: $(err fresh)"; exit 1; fi
fresh_compiled=$(count fresh compiled)
w=$(runs "$(exe fresh hello)" "$hello")
if [ -z "$w" ] && [ "${fresh_compiled:-0}" -gt 0 ]; then ok "fresh ($fresh_compiled units compiled)"; else no fresh "${w:-compiled '$fresh_compiled'}"; fi

# make
rm -rf "$store"
nz make "" NAZM_PRECOMPILE_TO="$store" -- build --no-cache --opt-level 2 hello.nz -o hello
n=$(find "$store" -name '*.nzo' 2> /dev/null | wc -l)
if [ "$st" -eq 0 ] && [ "$n" -gt 0 ]; then ok "make ($n entries filed)"; else no make "status $st, $n entries: $(err make)"; fi
nz make-tasks "" NAZM_PRECOMPILE_TO="$work/store-tasks" -- build --no-cache --opt-level 2 tasks.nz -o tasks
nz fresh-tasks "" -- build --build-report --opt-level 2 tasks.nz -o tasks

# shipped
nz shipped "$store" -- build --build-report --opt-level 2 hello.nz -o hello
sc=$(count shipped compiled) sr=$(count shipped reused)
if [ "$st" -ne 0 ]; then no shipped "status $st: $(err shipped)"
elif ! cmp -s "$(exe fresh hello)" "$(exe shipped hello)"; then no shipped "the executable is not the fresh build's bytes"
elif [ -n "$(runs "$(exe shipped hello)" "$hello")" ]; then no shipped "it does not run"
elif [ "${sc:-99}" -ge "$fresh_compiled" ] || [ "${sr:-0}" -lt 1 ]; then no shipped "compiled $sc (fresh $fresh_compiled), reused $sr: no unit came from the store"
else ok "shipped (byte-identical; compiled $sc, reused $sr, against $fresh_compiled compiled fresh)"; fi

# stale: one entry's last byte changed, which the entry's own digest refuses
rm -rf "$work/store-stale"; cp -R "$store" "$work/store-stale"
victim=$(find "$work/store-stale" -name '*.nzo' | sort | head -1)
size=$(wc -c < "$victim")
last=$(tail -c 1 "$victim" | od -An -tu1 | tr -d ' ')
new=$(( (last + 1) % 256 ))
{ head -c $((size - 1)) "$victim"; printf "$(printf '\\%03o' "$new")"; } > "$victim.new" && mv "$victim.new" "$victim"
nz stale "$work/store-stale" -- build --build-report --opt-level 2 hello.nz -o hello
rj=$(count stale rejected)
if [ "$st" -ne 0 ]; then no stale "status $st: $(err stale)"
elif [ "${rj:-0}" -lt 1 ]; then no stale "no entry was refused (rejected '$rj')"
elif ! cmp -s "$(exe fresh hello)" "$(exe stale hello)"; then no stale "the executable is not the fresh build's bytes"
else ok "stale (the changed entry refused, its unit compiled, the bytes the fresh build's)"; fi

# level: a --opt-level 0 build of the store's --opt-level 2 units
nz level0 "" -- build --build-report --opt-level 0 hello.nz -o hello
nz level "$store" -- build --build-report --opt-level 0 hello.nz -o hello
if [ "$st" -ne 0 ]; then no level "status $st: $(err level)"
elif [ "$(count level compiled)" != "$(count level0 compiled)" ]; then no level "a --opt-level 2 unit was used by a --opt-level 0 build (compiled $(count level compiled), without a store $(count level0 compiled))"
elif ! cmp -s "$(exe level0 hello)" "$(exe level hello)"; then no level "the executable is not the fresh build's bytes"
else ok "level (--opt-level 2 units are not offered to -O0)"; fi

# services: tasks.nz needs units hello's store has no `runtime` unit for
nz services "$store" -- build --build-report --opt-level 2 tasks.nz -o tasks
if [ "$st" -ne 0 ]; then no services "status $st: $(err services)"
elif ! cmp -s "$(exe fresh-tasks tasks)" "$(exe services tasks)"; then no services "the executable is not the fresh build's bytes"
elif [ "$(count services compiled)" -lt 1 ]; then no services "no unit was compiled, though the store holds no unit of this program's runtime"
else ok "services (the units the store lacks compiled; the bytes the fresh build's)"; fi
nz shipped-tasks "$work/store-tasks" -- build --build-report --opt-level 2 tasks.nz -o tasks
if [ "$st" -eq 0 ] && cmp -s "$(exe fresh-tasks tasks)" "$(exe shipped-tasks tasks)" \
    && [ "$(count shipped-tasks compiled)" -lt "$(count fresh-tasks compiled)" ]; then ok "services-shipped (a tasks program from its own store: byte-identical, fewer compiled)"
else no services-shipped "status $st, compiled $(count shipped-tasks compiled) against $(count fresh-tasks compiled): $(err shipped-tasks)"; fi

# missing
nz missing "$work/no-such-dir" -- build --build-report --opt-level 2 hello.nz -o hello
if [ "$st" -eq 0 ] && [ "$(count missing compiled)" = "$fresh_compiled" ] && cmp -s "$(exe fresh hello)" "$(exe missing hello)"; then ok missing
else no missing "status $st, compiled $(count missing compiled) (fresh $fresh_compiled): $(err missing)"; fi

# off: --no-cache reuses nothing
nz off "$store" -- build --build-report --no-cache --opt-level 2 hello.nz -o hello
if [ "$st" -eq 0 ] && [ "$(count off compiled)" = "$fresh_compiled" ] && cmp -s "$(exe fresh hello)" "$(exe off hello)"; then ok "off (--no-cache)"
else no off "status $st, compiled $(count off compiled) (fresh $fresh_compiled): $(err off)"; fi

printf 'precompiled: %d passed, %d failed\n' "$passed" "$failed"
[ "$failed" -eq 0 ]
