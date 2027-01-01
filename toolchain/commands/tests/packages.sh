#!/usr/bin/env bash
# Packages (`openspec/changes/packages`): workspaces and advisories. macOS and Linux.
#
#   packages.sh NAZM OUT [PART]...     NAZM_PIPELINE, NAZM_NZCG and NAZM_LIBRARY as for any checkout build
#
# Each refusal stands beside the same command accepted, so that neither passes for the wrong reason. Keys are made here and
# thrown away. Nothing outside OUT is written.
set -u
[ $# -ge 2 ] || { echo "usage: packages.sh NAZM OUT [workspace|audit]..." >&2; exit 5; }
case $(uname -s) in Darwin | Linux) ;; *) echo "skipped: macOS and Linux only so far"; exit 0 ;; esac
# Cargo's settings here ask for `main`'s result as a line of its own.
unset NAZM_RESULT_REPORT
nazm=$1; mkdir -p "$2"; out=$(cd "$2" && pwd -P); shift 2
[ $# -gt 0 ] || set -- workspace audit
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

audit() {
    part audit
    package dep shapes 1.2.0; printf 'pub fn sides() -> Int { 4 }\n' > dep/src/poly.nz
    package app app 0.1.0 'main = "main.nz"' '' '[dependencies]' 'shapes = { path = "../dep", version = "1.2.0" }'
    printf 'use "shapes:poly.nz"\n\nfn main() { println(sides()) }\n' > app/src/main.nz
    local today; today=$(date -u +%Y-%m-%d)
    # `advisories COUNT UPDATED [PACKAGE RANGES ID [LINE]]...` into db/advisories.toml.
    mkdir -p db
    top() { printf 'schema = "nazm.advisory-db/1"\nupdated = "%s"\ncount = %s\n' "$1" "$2" > db/advisories.toml; }
    one() { printf '\n[[advisory]]\nid = "%s"\npackage = "%s"\nseverity = "high"\ntitle = "a made-up defect"\naffected = [%s]\nfixed = ["1.2.3"]\n' "$1" "$2" "$3" >> db/advisories.toml; }

    top "$today" 1; one NZSEC-2027-1 shapes '">=1.0.0, <1.2.3"'
    want 1 'nothing was checked' "$nazm" audit app --db db
    want 1 'N0505' "$nazm" audit app --db db
    want 0 'wrote' "$nazm" lock app
    want 1 'NZSEC-2027-1 (high): shapes 1.2.0: a made-up defect' "$nazm" audit app --db db
    want 1 'fixed in 1.2.3; taken from path+../dep' "$nazm" audit app --db db/advisories.toml
    want 1 '"status":"findings","updated":"'"$today"'","advisories":1,"packages":2,"findings":[{"id":"NZSEC-2027-1","package":"shapes","version":"1.2.0"' "$nazm" audit app --db db --json
    want 0 'no finding, 1 ignored' "$nazm" audit app --db db --ignore NZSEC-2027-1
    want 0 '"status":"clean"' "$nazm" audit app --db db --ignore NZSEC-2027-1 --json
    want 1 'no such advisory' "$nazm" audit app --db db --ignore NZSEC-2027-2
    for hit in '"=1.2.0"' '"<=1.2.0"' '"<1.0.0", ">1.1.9"'; do top "$today" 1; one A shapes "$hit"; want 1 '1 finding' "$nazm" audit app --db db; done
    for miss in '"<1.2.0"' '">1.2.0"' '"=1.2.1"' '">=1.0.0, <1.1.0", ">=1.3.0"'; do top "$today" 1; one A shapes "$miss"; want 0 'looked up 2 packages among 1 advisory' "$nazm" audit app --db db; done
    top "$today" 1; one A other '">=0.0.0"'; want 0 'no finding' "$nazm" audit app --db db
    top "$today" 1; one A shapes '">=0.0.0"'; echo 'withdrawn = true' >> db/advisories.toml; want 0 'no finding' "$nazm" audit app --db db

    # A database that is missing, not valid or old: a failure, and never "no finding".
    want 3 'nothing was checked' "$nazm" audit app --db nowhere
    mkdir empty; want 3 'nothing was checked' "$nazm" audit app --db empty
    want 3 '"status":"not_checked"' "$nazm" audit app --db empty --json
    want 5 '--db' "$nazm" audit app
    top 2026-11-01 0; want 1 'days ago; `--max-age` allows 30' "$nazm" audit app --db db
    want 1 '"status":"not_checked"' "$nazm" audit app --db db --json
    want 0 'no finding' "$nazm" audit app --db db --max-age 100000
    top 2999-01-01 0; want 1 'in the future' "$nazm" audit app --db db
    top 2027-02-30 0; want 1 'not a date' "$nazm" audit app --db db
    top "$today" 2; one A other '"=1.0.0"'; want 1 'a part of it is missing' "$nazm" audit app --db db
    for wrong in '' '"1.2.0"' '"<1.2"' '"~1.2.0"' '">=1.0.0,"' '""'; do top "$today" 1; one A shapes "$wrong"; want 1 'is not an advisory database' "$nazm" audit app --db db; done
    top "$today" 2; one A shapes '"=9.0.0"'; one A shapes '"=9.0.0"'; want 1 'listed twice' "$nazm" audit app --db db
    top "$today" 1; one A shapes '"=9.0.0"'; echo 'afected = []' >> db/advisories.toml; want 1 'unknown field' "$nazm" audit app --db db
    top "$today" 1; one 'A\u001b[2K' shapes '"=1.2.0"'; want 1 'no plain `id`' "$nazm" audit app --db db
    printf 'not toml' > db/advisories.toml; want 1 'is not an advisory database' "$nazm" audit app --db db
    top "$today" 0; sed 's,db/1,db/2,' db/advisories.toml > t; mv t db/advisories.toml; want 1 'advisory-db/2' "$nazm" audit app --db db

    # A lockfile that is not the project's says nothing about it.
    top "$today" 0; want 0 'no finding' "$nazm" audit app --db db
    echo '// changed' >> dep/src/poly.nz; want 1 'nothing was checked' "$nazm" audit app --db db
    want 0 'wrote' "$nazm" lock app
    printf 'schema = "nazm.workspace/1"\nmembers = ["app", "dep"]\n' > nazm-workspace.toml
    want 0 'wrote' "$nazm" lock .
    top "$today" 1; one A shapes '"=1.2.0"'; want 1 'taken from path+dep' "$nazm" audit . --db db
    want 1 'taken from path+dep' "$nazm" audit app --db db
}

for p in "$@"; do "$p"; done
echo "packages: $ran checks, $bad failed ($*)"
[ "$bad" = 0 ]
