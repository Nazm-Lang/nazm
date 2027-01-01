#!/bin/bash
# wasm-toolchain W4 — WASI modules built by the Nazm toolchain, linked with `wasm-ld` and run under
# Node's `node:wasi` (`openspec/changes/wasm-toolchain/`, tasks 4.2 and 4.3; design D4 to D7).
#
#     cargo xtask contained wasi-run              (the only way to run it; it exports OUT's record)
#     toolchain/selfbuild/wasi-run.sh RECORD OUT  (inside the contained runner)
#
# The builder. RECORD is the directory `cargo xtask contained linux-selfbuild` exports
# (`linux-selfbuild.tar.gz` beside its `fixpoint.txt`). When it holds a passed aarch64 record of this
# very tree (its build-input digest is this one's, every stage 3 file has the digest the record gives
# and equals stage 2), the builder is that stage 3 (`nazm`, `pl`, `cg`), named by the record's digest.
# Otherwise (no record, or one of another tree) the script says so and builds stage 1 here from the
# Rust seed, as `linux-selfbuild.sh` does: the seed builds stage 0's builder, which builds stage 1's.
# The record this script writes names which builder it was.
#
# What it asks of the builder, every module linked by the line `link.txt` gives
# (`wasm-ld --stack-first -z stack-size=1048576 --export=_start -o module.wasm` and the objects in
# order, `/usr/lib/llvm-19/bin/wasm-ld`) and run by the `wasi.mjs` written beside the objects
# (`node --no-warnings --stack-size=16384 wasi.mjs module.wasm DIR ARGS...`, DIR preopened as `.`, the
# engine's stack larger than the module's so that the module's own stack check speaks first), in the
# container's cgroup with no network:
#   - the tour (`crates/nazm-cli/tests/wasi/tour.nz`, the seed's) at `-O0` and `-O2`: its arguments,
#     heap, strings, a closure, a file written and read back, a seek, metadata, the clock, a path
#     outside the preopen and a missing file refused — standard output the seed's test's text (but its
#     `0` line: `main`'s result is the exit status, written to no stream), status
#     0, the two files beneath the preopened directory and nowhere else, and every import of the
#     module `wasi_snapshot_preview1`'s (with `fd_write`, `args_get`, `path_open`, `clock_time_get`);
#   - a failure: a sleep of 120 ms waits, then an index out of range stops the module with status 2
#     and `nazm: error[N0405]`;
#   - what WASI preview 1 has not got (tasks, channels, networking) refused by name at build time,
#     status 1, no objects written;
#   - the corpus (`bench/compare/nazm`, `examples`, `compiler/conformance`, `tests/compat/v1/run` and
#     `trap`, `toolchain/codegen/tests/programs`): each program built for WASI at the default level;
#     one the driver refuses by name (`is WASI preview 1, one thread and no sockets`) is counted under
#     the parts it names; every other is linked and run, and built natively by the same builder
#     (`--backend llvm --no-cache --heap-limit 256M`, this machine's triple) and run, both with no
#     arguments, empty standard input and an empty working directory of their own (the preopen, for
#     WASI); standard output, standard error and status must be the native answer's byte for byte. The
#     one difference counted apart: a recursion the native build (an 8 MiB thread stack) finishes, stopped
#     under WASI by the module's 1 MiB stack with its own `N0408`, status 2, after a prefix of the native
#     output. A program the driver refuses with `N0381` (a C pointer, 64 bits, on a 32-bit target) is
#     counted as refused by name, `C-pointer`. A program whose link lacks only C functions it declares
#     itself (`extern "C"`) is counted apart, `foreign`: the driver leaves those to whoever links it.
#
# Nothing is timed; deadlines only stop a hung program. `OUT/wasi-run.txt` (`nazm.wasi-run/1`) is
# written last; its last line is `result passed` only when every check above passed.
set -u

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
stage_name=wasi-run
. "$root/toolchain/lib/stage.sh"

say() { printf '%s\n' "$*"; }
exec 3>&2
fail() { printf 'wasi-run: FAILED: %s\n' "$*" >&3; kill -TERM $$; exit 1; }
trap 'exit 1' TERM

[ $# -eq 2 ] || stage_fail "usage: wasi-run.sh RECORD OUT"
input=$1
out=$2
wasi=wasm32-wasip1

# --- the refusals: nothing has run when any of these stops the script ------------------------------
STAGE_HEAP=${STAGE_HEAP:-2G}
stage_init "$root" contained
heap=$STAGE_HEAP
[ "$heap" = 2G ] || stage_fail "refused [heap]: the builder is built with a 2 GiB counted heap, not $heap"
[ "$(uname -s)" = Linux ] || stage_fail "refused [not-linux]: this runs in the contained runner's Linux"
case $(uname -m) in
    aarch64 | arm64) target=aarch64-unknown-linux-gnu ;;
    *) stage_fail "refused [arch]: the builder is the aarch64 self-build's; this runs in the aarch64 image, not on $(uname -m)" ;;
esac
[ -n "$out" ] || stage_fail "usage: OUT is empty"
if [ -e "$out" ] && [ -n "$(ls -A "$out" 2> /dev/null)" ]; then
    stage_fail "refused [out-exists]: $out is not empty; give a new directory"
fi
wasm_ld=/usr/lib/llvm-19/bin/wasm-ld
[ -x "$wasm_ld" ] || stage_fail "refused [no-wasm-ld]: $wasm_ld is missing (Debian's lld-19; rebuild the image from docker/contained.Dockerfile)"
command -v node > /dev/null 2>&1 || stage_fail "refused [no-node]: node is missing (Debian's nodejs; rebuild the image from docker/contained.Dockerfile)"
for t in clang cc sha256sum tar timeout; do
    command -v "$t" > /dev/null 2>&1 || stage_fail "$t is required"
done
unset NAZM_PIPELINE NAZM_NZCG NAZM_LIBRARY NAZM_LIBEXEC NAZM_EXE

src_commit=${NAZM_SOURCE_COMMIT:-}
case $src_commit in
    *[!0-9a-f]* | '') stage_fail "refused [no-commit]: the source commit is not known (NAZM_SOURCE_COMMIT); run it through \`cargo xtask contained wasi-run\`" ;;
esac
src_clean=${NAZM_SOURCE_TREE_CLEAN:-unknown}
case $src_clean in yes | no) ;; *) stage_fail "refused [no-tree-state]: NAZM_SOURCE_TREE_CLEAN is yes or no, not '$src_clean'" ;; esac
src_digest=$(sh "$root/scripts/source-digest.sh" --root "$root" 2> /dev/null) || stage_fail "the build-input digest could not be taken"
sha256_of() { sha256sum "$1" 2> /dev/null | cut -d' ' -f1; }
seed=${NAZM:-$(stage_checkout_nazm "$root")}
. "$root/toolchain/selfbuild/stack.sh"
[ -x "$seed" ] || stage_fail "build the Rust seed first: cargo build -p nazm-cli"

mkdir -p "$out" || stage_fail "cannot create $out"
out=$(CDPATH= cd -- "$out" && pwd)
bad=0
errf="$out/.step.err"

# --- the builder: stage 3 of a passed record of this tree, or stage 1 built here from the seed --------
names="nazm pl cg"
builder='' builder_desc=''
rec="$input/fixpoint.txt"
if [ -f "$rec" ] && [ -f "$input/linux-selfbuild.tar.gz" ]; then
    rfield() { sed -n "s/^$1 //p" "$rec" | head -1; }
    why=
    [ "$(head -1 "$rec")" = "schema nazm.selfbuild-record/1" ] && [ "$(tail -1 "$rec")" = "result passed" ] || why="it is not a passed nazm.selfbuild-record/1"
    [ -n "$why" ] || { [ "$(rfield script)" = linux-selfbuild.sh ] && [ "$(rfield target)" = "$target" ] && [ "$(rfield heap-limit)" = 2G ]; } \
        || why="it is not an aarch64 linux-selfbuild.sh record at 2G"
    [ -n "$why" ] || [ "$(rfield build-input-digest)" = "$src_digest" ] \
        || why="it was built from the tree $(rfield build-input-digest) ($(rfield source-commit)), this is $src_digest"
    if [ -z "$why" ]; then
        mkdir -p "$out/builder"
        tar -C "$out/builder" -xzf "$input/linux-selfbuild.tar.gz" || fail "the record's archive does not unpack"
        brec="$out/builder/linux-selfbuild"
        cmp -s "$rec" "$brec/fixpoint.txt" || fail "the record's archive's fixpoint.txt is not the one beside it"
        for name in $names; do
            want=$(awk -v n="$name" '$1 == "sha256" && $2 == "stage3" && $3 == n { print $4 }' "$rec")
            prev=$(awk -v n="$name" '$1 == "sha256" && $2 == "stage2" && $3 == n { print $4 }' "$rec")
            [ -n "$want" ] && [ "$want" = "$prev" ] || fail "the record has no stage 3 $name equal to its stage 2"
            [ "$(sha256_of "$brec/stage3/$name")" = "$want" ] || fail "stage3/$name is not the file the record names"
        done
        builder="$brec/stage3"
        builder_desc="stage3 of the linux-selfbuild record $(sha256_of "$rec") ($(rfield source-commit))"
    else
        say "wasi-run: the record in $input is not this tree's builder ($why): stage 1 is built here from the seed"
    fi
else
    say "wasi-run: no linux-selfbuild record in $input: stage 1 is built here from the seed"
fi
if [ -z "$builder" ]; then
    # `linux-selfbuild.sh`'s stage 0 and stage 1, the builder's three only.
    progs="nazm:toolchain/commands/nazm.nz pl:toolchain/pipeline/main.nz cg:toolchain/codegen/main.nz"
    mkdir -p "$out/stage0" "$out/stage1"
    for p in $progs; do
        name=${p%%:*} src=${p#*:}
        timeout 1800 "$seed" build --backend llvm --no-cache --target "$target" --heap-limit "$heap" $(tool_stack "$src") "$root/$src" -o "$out/stage0/$name" \
            > "$out/stage0/$name.log" 2>&1 < /dev/null || fail "stage 0: the seed did not build $src: $(tail -5 "$out/stage0/$name.log")"
    done
    for p in $progs; do
        name=${p%%:*} src=${p#*:}
        NAZM_LIBRARY="$root/library" NAZM_PIPELINE="$out/stage0/pl" NAZM_NZCG="$out/stage0/cg" \
            timeout 1800 "$out/stage0/nazm" build --release --backend llvm --no-cache --target "$target" --heap-limit "$heap" $(tool_stack "$src") "$root/$src" -o "$out/stage1/$name" \
            > "$out/stage1/$name.log" 2>&1 < /dev/null || fail "stage 1: stage 0 did not build $src: $(tail -5 "$out/stage1/$name.log")"
    done
    builder="$out/stage1"
    builder_desc="stage1 built here from the seed $(sha256_of "$seed") (no record of this tree)"
fi
say "wasi-run: builder $builder_desc; commit $src_commit (clean: $src_clean), digest $src_digest"

{
    echo "source-commit: $src_commit"
    echo "source-tree-clean: $src_clean"
    echo "build-input-digest: $src_digest"
    echo "script: wasi-run.sh (target $wasi, native $target)"
    echo "kernel: $(uname -sr) $(uname -m)"
    echo "os-release: $(. /etc/os-release 2> /dev/null && echo "$PRETTY_NAME")"
    echo "clang --version:"; clang --version 2>&1
    echo "wasm-ld: $wasm_ld $("$wasm_ld" --version 2>&1 | head -1)"
    echo "lld-19: $(dpkg-query -W -f '${Package} ${Version}' lld-19 2>&1)"
    echo "node: $(command -v node) $(node --version 2>&1)"
    echo "nodejs: $(dpkg-query -W -f '${Package} ${Version}' nodejs 2>&1)"
    echo "cgroup memory.max: $(cat /sys/fs/cgroup/memory.max 2>&1)"
    echo "seed: $("$seed" --version 2> /dev/null)"
    echo "seed sha256: $(sha256_of "$seed")"
    echo "builder: $builder_desc"
    for name in $names; do echo "builder $name sha256: $(sha256_of "$builder/$name")"; done
} > "$out/environment.txt" 2>&1

# `nz DIR ARGS...`: the builder's `nazm` in DIR; its standard error in `$errf`; its status returned.
nz() {
    d=$1; shift
    (cd "$d" && NAZM_LIBRARY="$root/library" NAZM_PIPELINE="$builder/pl" NAZM_NZCG="$builder/cg" \
        timeout 900 "$builder/nazm" "$@" 2> "$errf" < /dev/null)
}
# `objects DIR SRC [OPT]`: SRC's WASI objects in DIR/out; status returned, standard error in DIR/build.err.
objects() {
    d=$1 src=$2 opt=${3:-}
    set -- build --target "$wasi"
    [ -z "$opt" ] || set -- "$@" --opt-level "$opt"
    nz "$d" "$@" --objects out "$src" > "$d/build.out"; s=$?
    cp "$errf" "$d/build.err"
    return $s
}
# `link DIR`: DIR/out/module.wasm, by the line DIR/out/link.txt gives; "" or why not.
link() {
    o=$1/out
    grep -qx "target $wasi" "$o/link.txt" 2> /dev/null || { echo "link.txt names no $wasi"; return; }
    objs=$(sed -n 's/^objects //p' "$o/link.txt")
    cmd=$(sed -n 's/^libraries none; //p' "$o/link.txt")
    case $cmd in "wasm-ld "*) ;; *) echo "link.txt has no wasm-ld line: '$cmd'"; return ;; esac
    [ -f "$o/wasi.mjs" ] || { echo "no wasi.mjs"; return; }
    # shellcheck disable=SC2086 # the line's words and the objects are link.txt's, split as written
    (cd "$o" && "$wasm_ld" ${cmd#wasm-ld } $objs) > "$1/link.log" 2>&1 || { echo "wasm-ld: $(head -c 600 "$1/link.log")"; return; }
}
# `run_wasi DIR ROOT ARGS...`: the module under Node's WASI, ROOT preopened; DIR/wasi.{out,err,status}.
# The engine's own stack is made larger than the module's (1 MiB, `link.txt`'s `-z stack-size`): a
# WebAssembly frame lives on V8's stack as well as on the module's, and at Node's default (about 984 KiB)
# V8 ends a deep recursion with its own `RangeError` and status 1 before the module's stack check can
# report `N0408` with status 2 (decisions-log 2026-12-02). 16 MiB for V8 under a 64 MiB thread stack.
run_wasi() {
    d=$1 r=$2; shift 2
    mkdir -p "$r"
    (ulimit -s 65536 && cd "$d/out" && timeout 300 node --no-warnings --stack-size=16384 wasi.mjs module.wasm "$r" "$@" \
        > "$d/wasi.out" 2> "$d/wasi.err" < /dev/null)
    echo $? > "$d/wasi.status"
}
# `imports FILE`: every import of a module, `MODULE NAME KIND` a line.
imports() {
    node --no-warnings -e '
const m = new WebAssembly.Module(require("fs").readFileSync(process.argv[1]));
for (const i of WebAssembly.Module.imports(m)) console.log(`${i.module} ${i.name} ${i.kind}`);' "$1"
}

# --- (1): the tour at -O0 and -O2 ------------------------------------------------------------------
tour_want="$out/tour.expected"
# The seed's test's lines but its last: `main`'s result is the exit status and is written to no stream
# (`docs/user/spec.md`, *`main`'s result is the exit status*), so the seed's ignored test, which still
# expects a `0` line, is older than the spec (decisions-log 2026-12-02).
printf 'args 3\nbuilt 215\nwritten under WASI\nseek 456\nsize 10\nclock ok\noutside refused\nmissing refused\n' > "$tour_want"
tours=0
for opt in 0 2; do
    d="$out/tour-O$opt"
    mkdir -p "$d"
    if ! objects "$d" "$root/crates/nazm-cli/tests/wasi/tour.nz" "$opt"; then
        say "  tour -O$opt: not built: $(head -c 600 "$d/build.err")"; continue
    fi
    why=$(link "$d")
    [ -z "$why" ] || { say "  tour -O$opt: not linked: $why"; continue; }
    run_wasi "$d" "$d/root" x y z
    why=
    [ "$(cat "$d/wasi.status")" = 0 ] || why="status $(cat "$d/wasi.status"): $(head -c 400 "$d/wasi.err")"
    cmp -s "$tour_want" "$d/wasi.out" || why="$why; printed: $(head -c 400 "$d/wasi.out" | tr '\n' '|')"
    [ "$(cat "$d/root/note.txt" 2> /dev/null)" = "written under WASI" ] || why="$why; root/note.txt is not the line it wrote"
    [ "$(cat "$d/root/data.bin" 2> /dev/null)" = 0123456789 ] || why="$why; root/data.bin is not 0123456789"
    [ "$(ls -A "$d/root" | tr '\n' ' ')" = "data.bin note.txt " ] || why="$why; root holds $(ls -A "$d/root" | tr '\n' ' ')"
    imports "$d/out/module.wasm" > "$d/imports.txt" 2>&1 || why="$why; its imports could not be read: $(head -c 300 "$d/imports.txt")"
    n=$(wc -l < "$d/imports.txt" | tr -d ' ')
    [ "$n" -gt 0 ] || why="$why; no imports"
    others=$(awk '$1 != "wasi_snapshot_preview1" || $3 != "function"' "$d/imports.txt")
    [ -z "$others" ] || why="$why; imports not WASI's: $(echo "$others" | tr '\n' ',')"
    for f in fd_write args_get path_open clock_time_get; do
        grep -q "^wasi_snapshot_preview1 $f function\$" "$d/imports.txt" || why="$why; no import of $f"
    done
    if [ -z "$why" ]; then
        tours=$((tours + 1))
        say "tour -O$opt: passed: printed the tour's eight lines, status 0, wrote note.txt and data.bin beneath its preopen only, $n imports, every one wasi_snapshot_preview1's"
    else
        say "  tour -O$opt: FAILED: ${why#; }"
    fi
done
[ "$tours" -eq 2 ] || bad=$((bad + 1))

# --- (2): a failure, after a sleep --------------------------------------------------------------------
d="$out/failure"
mkdir -p "$d"
cat > "$d/prog.nz" << 'EOF'
use "@std/io";
use "@std/time";
fn main(io: IoCap, t: TimeCap) -> Int ! { io } {
    let a = time_ms(t);
    time_sleep(t, time_duration_ms(120));
    let waited = time_ms(t) - a;
    io_println(io, if waited >= 120 { "slept" } else { int_to_str(waited) });
    let v = vec_new[Int]();
    vec_get(v, args_count())
}
EOF
failure=0
if ! objects "$d" prog.nz; then
    say "  failure: not built: $(head -c 600 "$d/build.err")"
else
    why=$(link "$d")
    if [ -n "$why" ]; then say "  failure: not linked: $why"
    else
        run_wasi "$d" "$d/root"
        if [ "$(cat "$d/wasi.out")" = slept ] && [ "$(cat "$d/wasi.status")" = 2 ] && grep -q 'nazm: error\[N0405\]' "$d/wasi.err"; then
            failure=1
            say "failure: passed: the sleep waited (printed 'slept'), then status 2 with $(grep -o 'nazm: error\[N0405\][^:]*' "$d/wasi.err" | head -1)"
        else
            say "  failure: FAILED: status $(cat "$d/wasi.status"), printed '$(head -c 200 "$d/wasi.out")', said '$(head -c 400 "$d/wasi.err")'"
        fi
    fi
fi
[ "$failure" -eq 1 ] || bad=$((bad + 1))

# --- (3): what WASI preview 1 has not got, refused by name --------------------------------------------
refusals=0
refused_part() { # NAME PART SOURCE
    d="$out/refuse-$1"
    mkdir -p "$d"
    printf '%s' "$3" > "$d/prog.nz"
    objects "$d" prog.nz; s=$?
    if [ "$s" -eq 1 ] && grep -qF 'is WASI preview 1, one thread and no sockets' "$d/build.err" && grep -qF "$2" "$d/build.err" && [ ! -e "$d/out" ]; then
        refusals=$((refusals + 1))
    else
        say "  refusal $1: FAILED: status $s, out $([ -e "$d/out" ] && echo written || echo absent): $(head -c 400 "$d/build.err")"
    fi
}
refused_part tasks tasks 'fn work(n: Int) -> Int ! {} { n }
fn main(t: SpawnCap) -> Int ! { spawn } { scope { spawn work(1); } 0 }
'
refused_part channels channels 'fn main() -> Int ! {} { let c = chan_new_of[Int](1); chan_send_of(c, 1); 0 }
'
refused_part networking networking 'use "@std/net";
use "@std/ioerror";
fn main(net: NetCap) -> Int ! { io } { match tcp_listen(net, "127.0.0.1:0") { Result.Ok(value: l) => 1, Result.Err(error: e) => 0, } }
'
say "refusals: $refusals of 3 (tasks, channels, networking) refused by name at build time, status 1, no objects"
[ "$refusals" -eq 3 ] || bad=$((bad + 1))

# --- (4): the corpus, each program's WASI answer against its native one --------------------------------
corpus_files() {
    for f in "$root"/bench/compare/nazm/*.nz "$root"/examples/*.nz "$root"/compiler/conformance/*.nz "$root"/compiler/conformance/modules/*/main.nz "$root"/toolchain/conformance/parity/[!h]*.nz \
        "$root"/tests/compat/v1/run/*.nz "$root"/tests/compat/v1/run/*/main.nz "$root"/tests/compat/v1/trap/*.nz \
        "$root"/toolchain/codegen/tests/programs/*.nz; do
        [ -f "$f" ] && echo "${f#"$root"/}"
    done
}
# `wasi_parts FILE`: the parts a refusal by name in FILE names, `,`-separated, or "" when FILE holds
# none: the WASI sentence's parts (`wasi_unhosted`'s labels, `toolchain/pipeline/rtgen.nz`, spaces as
# `-`), and `C-pointer` for N0381 (a C pointer crossing as 64 bits on a 32-bit target).
wasi_parts() {
    {
        if grep -qF 'is WASI preview 1, one thread and no sockets' "$1"; then
            grep -oE '(strings|sequences|input and output|tasks|channels|task joins|closures|numbers|files and handles|networking|128-bit integers|TLS|C library|hosted base) \(`' "$1" \
                | sed 's/ (`$//; s/ /-/g'
            if grep -qF '`c_errno()` (N0613' "$1"; then echo c_errno; fi
        fi
        if grep -q 'error\[N0381\]' "$1"; then echo C-pointer; fi
    } | sort -u | tr '\n' ',' | sed 's/,$//'
}
# `own_foreign LINK-LOG FILE`: the undefined symbols of a failed link, `,`-separated, when the link failed for
# nothing else and each is a C function FILE itself declares (`extern "C" fn f(…) = "symbol";`): the driver
# leaves those to whoever links the objects (`wasi_unhosted`'s `foreign`). "" otherwise.
own_foreign() {
    grep -E '^wasm-ld: error: ' "$1" | grep -qvE ': undefined symbol: [A-Za-z0-9_.$]+$' && return
    undef=$(sed -n 's/^wasm-ld: error: .*: undefined symbol: \([A-Za-z0-9_.$]*\)$/\1/p' "$1" | sort -u)
    [ -n "$undef" ] || return
    for u in $undef; do
        grep -qE "^[[:space:]]*extern \"C\" fn .*= \"$u\";" "$2" || return
    done
    echo "$undef" | tr '\n' ',' | sed 's/,$//'
}
agree=0 differ=0 stack=0 refused=0 foreign=0 unbuilt=0 nonative=0 total=0
: > "$out/corpus.txt"
: > "$out/refused-parts.txt"
for rel in $(corpus_files); do
    total=$((total + 1))
    n=$(echo "$rel" | tr '/.' '__')
    d="$out/corpus/$n"
    mkdir -p "$d"
    if ! objects "$d" "$root/$rel"; then
        parts=$(wasi_parts "$d/build.err")
        if [ -n "$parts" ] && [ ! -e "$d/out" ]; then
            refused=$((refused + 1))
            echo "$parts" | tr ',' '\n' >> "$out/refused-parts.txt"
            echo "refused $rel $parts" >> "$out/corpus.txt"
        else
            unbuilt=$((unbuilt + 1))
            echo "not-built $rel" >> "$out/corpus.txt"
            say "  not built for WASI, and not refused by name: $rel: $(head -c 400 "$d/build.err")"
        fi
        continue
    fi
    why=$(link "$d")
    if [ -n "$why" ]; then
        missing=$(own_foreign "$d/link.log" "$root/$rel")
        if [ -n "$missing" ]; then
            foreign=$((foreign + 1)); echo "foreign $rel $missing" >> "$out/corpus.txt"
            say "  left to its linker: $rel: its own C function, which WASI has no library for: $missing"; continue
        fi
        unbuilt=$((unbuilt + 1)); echo "not-linked $rel" >> "$out/corpus.txt"; say "  not linked: $rel: $why"; continue
    fi
    if ! nz "$d" build --backend llvm --no-cache --target "$target" --heap-limit 256M "$root/$rel" -o native > "$d/native.build.out"; then
        cp "$errf" "$d/native.build.err"
        nonative=$((nonative + 1)); echo "no-native $rel" >> "$out/corpus.txt"
        say "  built for WASI but not natively: $rel: $(head -c 400 "$d/native.build.err")"; continue
    fi
    mkdir -p "$d/nroot"
    (cd "$d/nroot" && timeout 120 ../native > "$d/native.out" 2> "$d/native.err" < /dev/null; echo $? > "$d/native.status")
    run_wasi "$d" "$d/wroot"
    if cmp -s "$d/native.out" "$d/wasi.out" && cmp -s "$d/native.err" "$d/wasi.err" && cmp -s "$d/native.status" "$d/wasi.status"; then
        agree=$((agree + 1)); echo "agree $rel status $(cat "$d/wasi.status")" >> "$out/corpus.txt"
    elif [ "$(cat "$d/wasi.status")" = 2 ] && grep -q '^nazm: error\[N0408\]' "$d/wasi.err" && ! grep -q 'N0408' "$d/native.err" \
        && [ "$(head -c "$(wc -c < "$d/wasi.out")" "$d/native.out" | cmp -s - "$d/wasi.out" && echo prefix)" = prefix ]; then
        # The one difference a WASI module may show: its stack is 1 MiB (`link.txt`'s `-z stack-size`, which
        # `--stack-size` cannot change on wasm32), a native thread's is 8 MiB; a recursion the native build
        # finishes stops earlier with the module's own N0408, status 2, having printed a prefix of the
        # native output. Counted and named, never as agreement.
        stack=$((stack + 1)); echo "stack $rel N0408 at $(sed -n 's/.* at //p' "$d/wasi.err" | head -1), natively status $(cat "$d/native.status")" >> "$out/corpus.txt"
        say "  stopped by WASI's 1 MiB stack (N0408) where the native build went deeper: $rel (natively status $(cat "$d/native.status"): $(head -c 200 "$d/native.err"))"
    else
        differ=$((differ + 1)); echo "differ $rel" >> "$out/corpus.txt"
        say "  differs from its native answer: $rel (status $(cat "$d/native.status") natively, $(cat "$d/wasi.status") under WASI)"
        for x in out err; do
            cmp -s "$d/native.$x" "$d/wasi.$x" || say "    std$x: $(diff "$d/native.$x" "$d/wasi.$x" | head -6 | cut -c1-200 | tr '\n' '|')"
        done
    fi
done
byparts=$(sort "$out/refused-parts.txt" | uniq -c | awk '{ printf "%s%s %s", sep, $2, $1; sep = ", " }')
say "corpus: $total programs; $agree agree with their native answers, $stack stopped earlier by WASI's 1 MiB stack (N0408), $differ differ; $refused refused by name ($byparts); $foreign left to their linker (their own C functions); $unbuilt neither built nor refused by name; $nonative not built natively"
[ "$differ" -eq 0 ] && [ "$unbuilt" -eq 0 ] && [ "$nonative" -eq 0 ] || bad=$((bad + 1))

[ "$(sh "$root/scripts/source-digest.sh" --root "$root" 2> /dev/null || echo unknown)" = "$src_digest" ] \
    || fail "the tree changed during the run (the build-input digest)"

result=passed
[ "$bad" -eq 0 ] || result=failed
{
    echo "schema nazm.wasi-run/1"
    echo "script wasi-run.sh"
    echo "target $wasi"
    echo "native $target"
    echo "source-commit $src_commit"
    echo "source-tree-clean $src_clean"
    echo "build-input-digest $src_digest"
    echo "builder $builder_desc"
    for name in $names; do echo "sha256 builder $name $(sha256_of "$builder/$name")"; done
    echo "environment-sha256 $(sha256_of "$out/environment.txt")"
    echo "environment-node $(node --version 2>&1)"
    echo "environment-wasm-ld $("$wasm_ld" --version 2>&1 | head -1)"
    echo "tour $tours of 2 (-O0, -O2)"
    echo "failure $failure of 1 (status 2, N0405, after a sleep)"
    echo "refusals $refusals of 3 (tasks, channels, networking)"
    echo "corpus total $total agree $agree stack $stack differ $differ refused $refused foreign $foreign unbuilt $unbuilt no-native $nonative"
    echo "corpus refused-parts $byparts"
    sed 's/^/program /' "$out/corpus.txt"
    echo "result $result"
} > "$out/wasi-run.txt.part" && mv "$out/wasi-run.txt.part" "$out/wasi-run.txt" || fail "could not write $out/wasi-run.txt"
say "wasi-run: $result: tour $tours of 2, failure $failure of 1, refusals $refusals of 3, corpus $agree agree, $stack stopped by the 1 MiB stack, $differ differ, $refused refused by name ($byparts)"
[ "$result" = passed ] || fail "$bad checks failed"
