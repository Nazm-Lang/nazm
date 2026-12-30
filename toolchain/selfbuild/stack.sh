# shellcheck shell=bash
# The stack the toolchain's own programs run on. Read by the self-builds, which build the nine of
# `programs.txt`, and by `xtask/tests/nazm_tools.rs`. `root` is the checkout.
#
# The front end and the lowering go down one call for each level a program nests. The language allows
# 512 levels (`N0102`); on the 8 MiB a system gives a main thread some shapes ended the compiler with
# `N0408` at about 70. Only pages that are touched cost memory.
TOOL_STACK=128M

# `tool_stack SOURCE`: the options that size SOURCE's stack: none unless `programs.txt` names it, so a
# program of the corpus runs on the same stack as the one it is compared with.
tool_stack() {
    if awk -v want="${1#"$root/"}" '!/^#/ && $3 == want { found = 1 } END { exit !found }' "$root/toolchain/selfbuild/programs.txt"; then
        echo "--stack-size $TOOL_STACK"
    fi
}
