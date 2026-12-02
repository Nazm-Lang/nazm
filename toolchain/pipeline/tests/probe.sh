#!/bin/bash
# The backend probe `nazm build` makes before it keys an object (`crates/nazm-cli/src/backend.rs`,
# `probe`): `clang -###` for compiling an empty `probe.ll` at -O0 for the host, or with
# `-target $TARGET` for another target (8.8), with only the variables the build passes to it.
# Writes the report to DIR/probe.report and prints what `pipeline backend` makes of it: the
# backend identity and configuration, as object keys carry them; FLAG... are the pipeline's
# (`--seed-runtime`: the frozen seed's runtime identity, which `nazm build` keys its objects by).
#
#     [TARGET=TRIPLE] toolchain/pipeline/tests/probe.sh PIPELINE DIR [FLAG...]
set -u
P=$1
DIR=$(cd "$2" && pwd)
shift 2
: > "$DIR/probe.ll"
pass=()
for v in PATH LD_LIBRARY_PATH TMPDIR DEVELOPER_DIR SDKROOT MACOSX_DEPLOYMENT_TARGET \
    IPHONEOS_DEPLOYMENT_TARGET TVOS_DEPLOYMENT_TARGET WATCHOS_DEPLOYMENT_TARGET XROS_DEPLOYMENT_TARGET; do
    if [ -n "${!v+x}" ]; then pass+=("$v=${!v}"); fi
done
extra=()
if [ -n "${TARGET:-}" ]; then extra=(-target "$TARGET"); fi
# WASI is compiled with bulk memory (`target_args`, Gate 3).
if [ "${TARGET:-}" = wasm32-wasip1 ]; then extra=(-target wasm32-wasip1 -mbulk-memory); fi
case "$(uname -s)" in Linux) [ -z "${TARGET:-}" ] && extra=(-ffunction-sections -fdata-sections) ;; esac
env -i ${pass[@]+"${pass[@]}"} clang -### -O0 -Wno-override-module -c ${extra[@]+"${extra[@]}"} -o "$DIR/probe.o" "$DIR/probe.ll" 2> "$DIR/probe.report"
rm -f "$DIR/probe.ll"
: "${STAGE_RUN:?run this through the suite: toolchain/pipeline/tests/run.sh}"
# run.sh's `sr` waits out a host-run refused while another stage or a contained workload has the host.
if declare -F sr > /dev/null; then run=sr; else run=$STAGE_RUN; fi
"$run" 300 "$P" "$@" backend "$DIR/probe.report" "$DIR/probe.ll" "$DIR/probe.o"
