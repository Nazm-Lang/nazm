#!/usr/bin/env bash
# Packages (`openspec/changes/packages`): workspaces. macOS and Linux.
#
#   packages.sh NAZM OUT [PART]...     NAZM_PIPELINE, NAZM_NZCG and NAZM_LIBRARY as for any checkout build
#
# Each refusal stands beside the same command accepted, so that neither passes for the wrong reason. Keys are made here and
# thrown away. Nothing outside OUT is written.
set -u
[ $# -ge 2 ] || { echo "usage: packages.sh NAZM OUT [workspace]..." >&2; exit 5; }
case $(uname -s) in Darwin | Linux) ;; *) echo "skipped: macOS and Linux only so far"; exit 0 ;; esac
# Cargo's settings here ask for `main`'s result as a line of its own.
unset NAZM_RESULT_REPORT
nazm=$1; mkdir -p "$2"; out=$(cd "$2" && pwd -P); shift 2
[ $# -gt 0 ] || set -- workspace
ran=0; bad=0

# `want STATUS TEXT COMMAND...`: the command ends with STATUS and what it writes holds TEXT.
want() {
    local status=$1 text=$2 said got
    shift 2
    said=$("$@" 2>&1); got=$?
    ran=$((ran + 1))
    if [ "$got" != "$status" ] || [[ "$said" != *"$text"* ]]; then
        bad=$((bad + 1))
        echo "FAILED line ${BASH_LINENO[0]}: wanted $status and \`$text\`, got $got: $*"
        printf '%s\n' "$said" | head -12 | sed 's/^/    /'
    fi
}
# `same A B`: two files of the same bytes.
same() { ran=$((ran + 1)); cmp -s "$1" "$2" || { bad=$((bad + 1)); echo "FAILED line ${BASH_LINENO[0]}: $1 and $2 differ"; }; }
# `package DIR NAME VERSION [LINE]...`: a manifest whose last lines are those given, and an empty source root.
package() {
    local dir=$1 name=$2 version=$3
    shift 3
    mkdir -p "$dir/src"
    { printf 'schema = "nazm.package/1"\n\n[package]\nname = "%s"\nversion = "%s"\nroot = "src"\n' "$name" "$version"
      for line in "$@"; do printf '%s\n' "$line"; done; } > "$dir/nazm.toml"
}
part() { rm -rf "$out/$1"; mkdir -p "$out/$1"; cd "$out/$1" || exit 1; }

workspace() {
    part workspace
    package ws/libs/geo geo 1.0.0
    printf 'pub fn area(w: Int, h: Int) -> Int { w * h }\n\n@test\nfn area_of_two() -> Result[Int, Str] { if area(1, 2) == 2 { Ok(0) } else { Err("no") } }\n' > ws/libs/geo/src/geo.nz
    package ws/app app 0.1.0 'main = "main.nz"' '' '[dependencies]' 'geo = { path = "../libs/geo", version = "1.0.0" }'
    printf 'use "geo:geo.nz"\n\nfn main() { println(area(3, 4)) }\n' > ws/app/src/main.nz
    package ws/tool tool 0.2.0 'main = "main.nz"'
    printf 'fn main() { println(7) }\n' > ws/tool/src/main.nz
    list() { { printf 'schema = "nazm.workspace/1"\nmembers = [%s]\n' "$1"; [ $# -lt 2 ] || printf '%s\n' "${@:2}"; } > ws/nazm-workspace.toml; }

    # A project that no workspace lists answers as it always did.
    want 0 'wrote ws/app/nazm.lock (2 packages)' "$nazm" lock ws/app
    cp ws/app/nazm.lock alone.lock
    list '"tool"'
    want 0 'ws/app/nazm.lock is up to date' "$nazm" lock ws/app
    same ws/app/nazm.lock alone.lock
    rm ws/app/nazm.lock

    list '"app", "libs/geo", "tool"'
    want 0 'wrote ws/nazm.lock (3 packages)' "$nazm" lock ws
    want 0 'up to date' "$nazm" lock ws/app
    want 1 '' test -e ws/app/nazm.lock
    want 0 'check tool' "$nazm" check --locked ws
    want 0 'ok' "$nazm" check --locked ws/app
    want 0 'ok' "$nazm" check --locked ws/app/src/main.nz
    want 0 'ok' "$nazm" check --locked ws/libs/geo
    want 0 'check geo' "$nazm" check ws --member geo
    want 5 'has no member `nowhere`' "$nazm" check ws --member nowhere
    want 5 'is not a directory with a `nazm-workspace.toml`' "$nazm" check ws/app --member app
    want 5 'has 2 members to run' "$nazm" run ws
    want 0 '12' "$nazm" run ws --member app
    want 0 '7' "$nazm" run --interpret ws --member tool
    want 1 'no member chosen' "$nazm" run ws --member geo
    want 0 'build tool' "$nazm" build ws --locked -o built
    want 0 '12' built/app
    want 0 '7' built/tool
    want 1 '' test -e built/geo
    want 0 '1 passed' "$nazm" test ws
    want 3 'no test cases' "$nazm" test ws --member tool

    # One member's sources change: the one lockfile holds them all.
    cp ws/libs/geo/src/geo.nz geo.nz
    printf 'pub fn more() -> Int { 1 }\n' >> ws/libs/geo/src/geo.nz
    want 1 'N0507' "$nazm" check --locked ws/app
    want 1 'N0507' "$nazm" check --locked ws/libs/geo
    want 1 'N0507' "$nazm" build --locked ws/tool -o t
    want 1 'N0507' "$nazm" check --locked ws
    cp geo.nz ws/libs/geo/src/geo.nz
    want 0 'ok' "$nazm" check --locked ws/app
    # A member's error is the workspace's status, and the others are still checked.
    printf 'fn main() { println(x) }\n' > ws/app/src/main.nz
    want 1 'check tool' "$nazm" check ws
    printf 'use "geo:geo.nz"\n\nfn main() { println(area(3, 4)) }\n' > ws/app/src/main.nz

    # What is not a workspace is refused by every command.
    package outside outside 1.0.0 'main = "main.nz"'; cp ws/tool/src/main.nz outside/src/
    package twin app 1.0.0 'main = "main.nz"'; cp ws/tool/src/main.nz twin/src/
    for m in '"app", "../outside"' "\"$out/workspace/outside\"" '"app", "libs/../../outside"' '"app", "app/"' '"app", "./app"' '"app", "app"' '' '"app", "nowhere"' '"libs"' '"."' '"app\\.."'; do
        list "$m"
        want 1 'N0515' "$nazm" lock ws
        want 1 'N0515' "$nazm" check ws
    done
    ln -s ../outside ws/link
    list '"app", "link"'
    want 1 'N0515]: `' "$nazm" lock ws
    want 1 'is outside the workspace' "$nazm" build ws -o t
    rm ws/link; ln -s app ws/alias
    list '"app", "alias"'
    want 1 'is listed twice' "$nazm" lock ws
    rm ws/alias; cp -R twin ws/twin
    list '"app", "twin"'
    want 1 'N0503' "$nazm" lock ws
    rm -r ws/twin
    list '"app"' 'default = "app"'
    want 1 'N0515' "$nazm" lock ws
    want 1 'N0515' "$nazm" check --locked ws/app
    list '"app"'; sed 's,workspace/1,workspace/2,' ws/nazm-workspace.toml > t.toml; mv t.toml ws/nazm-workspace.toml
    want 1 'nazm.workspace/2' "$nazm" lock ws
    list '"app", "libs/geo"'; cp ws/tool/nazm.toml ws/nazm.toml
    want 1 'N0515' "$nazm" lock ws
    rm ws/nazm.toml
    want 0 'wrote' "$nazm" lock ws
}

for p in "$@"; do "$p"; done
echo "packages: $ran checks, $bad failed ($*)"
[ "$bad" = 0 ]
