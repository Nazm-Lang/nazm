#!/usr/bin/env bash
# Packages (`openspec/changes/packages`): workspaces, advisories, signed registries, and that no package runs
# code when it is built. macOS and Linux.
#
#   packages.sh NAZM OUT [PART]...     NAZM_PIPELINE, NAZM_NZCG and NAZM_LIBRARY as for any checkout build
#
# Each refusal stands beside the same command accepted, so that neither passes for the wrong reason. Keys are made here and
# thrown away. Nothing outside OUT is written.
set -u
[ $# -ge 2 ] || { echo "usage: packages.sh NAZM OUT [workspace|audit|signed|scripts]..." >&2; exit 5; }
case $(uname -s) in Darwin | Linux) ;; *) echo "skipped: macOS and Linux only so far"; exit 0 ;; esac
# Cargo's settings here ask for `main`'s result as a line of its own.
unset NAZM_RESULT_REPORT
nazm=$1; mkdir -p "$2"; out=$(cd "$2" && pwd -P); shift 2
[ $# -gt 0 ] || set -- workspace audit signed scripts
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
    want 0 '{"schema":"nazm.command-summary/1","command":"check"' "$nazm" check ws --member tool --summary-json
    want 1 '' sh -c "'$nazm' check ws --member tool --summary-json 2>&1 | grep '^nazm:'"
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
    mkdir ws/tool/tests; printf 'fn main() { println(8) }\n' > ws/tool/tests/eight.nz; printf '8\n0\n' > ws/tool/tests/eight.expected
    want 0 '2 of 2 passed' "$nazm" test ws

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
    mkfifo pipe; want 3 'is not a file' "$nazm" audit app --db pipe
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

signed() {
    part signed
    for k in root root2 pub1 pub2 stranger; do ssh-keygen -q -t ed25519 -N '' -C made-for-a-test -f "$k" || exit 1; done
    half() { cut -d' ' -f1,2 "$1.pub"; }
    trust() { printf 'schema = "nazm.trust/1"\nname = "%s"\nroots = ["%s"]\n' "$2" "$(half "$3")" > "$1"; }
    # `resign FILE KEY NAMESPACE`: FILE as it is now, signed without `nazm`.
    resign() { rm -f "$1.sig"; ssh-keygen -q -Y sign -n "$3" -f "$2" "$1" 2> /dev/null; }
    # `back FROM`: the registry as the copy FROM is.
    back() { rm -rf reg; cp -R "$1" reg; }
    package shapes-1.0 shapes 1.0.0; printf 'pub fn sides() -> Int { 4 }\n' > shapes-1.0/src/poly.nz
    package shapes-1.1 shapes 1.1.0; printf 'pub fn sides() -> Int { 5 }\n' > shapes-1.1/src/poly.nz
    package shapes-1.2 shapes 1.2.0; cp shapes-1.1/src/poly.nz shapes-1.2/src/
    package app app 0.1.0 'main = "main.nz"' '' '[dependencies]' 'shapes = { version = "^1.0.0" }' '' '[registry]' 'path = "../reg"'
    printf 'use "shapes:poly.nz"\n\nfn main() { println(sides()) }\n' > app/src/main.nz

    # Without signatures, as it always was; and the shipped commands take its packages.
    mkdir reg
    want 0 'published 1.0.0' "$nazm" publish shapes-1.0 --registry reg
    want 0 'wrote' "$nazm" lock app
    want 0 'nazm.lock/1' cat app/nazm.lock
    want 0 'ok' "$nazm" check --locked app
    want 0 '4' "$nazm" run --locked app
    want 0 '4' "$nazm" run --interpret app
    want 0 '' "$nazm" build app -o a1 --provenance a1.json
    want 0 '"name": "shapes"' cat a1.json
    want 0 '4' ./a1
    cp -R reg unsigned; cp app/nazm.lock unsigned.lock
    sed 's/{ 4 }/{ 6 }/' reg/packages/shapes/1.0.0/src/poly.nz > t; mv t reg/packages/shapes/1.0.0/src/poly.nz
    want 1 'N0507' "$nazm" check app
    want 1 'N0507' "$nazm" build app -o a2
    want 1 'N0507' "$nazm" run app
    back unsigned

    # The registry is signed.
    want 1 'is not signed' "$nazm" publish shapes-1.1 --registry reg --key pub1 --trust none
    want 5 '--name NAME' "$nazm" registry keys reg --root-key root --add pub1.pub
    want 1 'not a signing key too' "$nazm" registry keys reg --root-key root --name demo --add root.pub
    want 0 'version 1 of the keys of `demo`: 1 live, 0 revoked' "$nazm" registry keys reg --root-key root --name demo --add pub1.pub
    trust demo.trust demo root
    want 1 'nothing was signed' "$nazm" registry sign reg --key pub1 --trust demo.trust
    want 0 'adopted: shapes 1.0.0' "$nazm" registry sign reg --key pub1 --trust demo.trust --adopt
    # A project that names no key does not read a signed registry unchecked.
    want 1 'N0516' "$nazm" check app
    want 1 'N0516' "$nazm" lock app
    cp demo.trust app/nazm-trust.toml
    want 1 'N0506' "$nazm" check --locked app
    want 0 'ok' "$nazm" check app
    want 0 'wrote' "$nazm" lock app
    want 0 'sequence = 1' cat app/nazm.lock
    want 0 'nazm.lock/3' cat app/nazm.lock
    want 0 '4' "$nazm" run --locked app
    cp -R reg first; cp app/nazm.lock first.lock

    # Publishing and yanking need a live key, and sign what they did.
    want 1 'needs `--key KEY` and `--trust FILE`' "$nazm" publish shapes-1.1 --registry reg
    want 1 'is not a signing key' "$nazm" publish shapes-1.1 --registry reg --key stranger --trust demo.trust
    want 1 'is not a signing key' "$nazm" registry sign reg --key stranger --trust demo.trust
    trust other.trust other root; trust wrong.trust demo root2
    want 1 'is of the registry `demo`' "$nazm" publish shapes-1.1 --registry reg --key pub1 --trust other.trust
    want 1 'not signed by a root key' "$nazm" publish shapes-1.1 --registry reg --key pub1 --trust wrong.trust
    want 0 'published 1.1.0' "$nazm" publish shapes-1.1 --registry reg --key pub1 --trust demo.trust
    want 0 'sequence = 2' cat reg/registry.toml
    want 0 'ok' "$nazm" check --locked app
    want 0 'wrote' "$nazm" lock app
    want 0 'up to date' "$nazm" lock app
    want 0 'shapes 1.0.0 → 1.1.0' "$nazm" update app
    want 0 '5' "$nazm" run --locked app
    package look 1shapes 1.0.0; sed 's/1shapes/sh-apes/' look/nazm.toml > t; mv t look/nazm.toml
    want 1 'looks like `shapes`' "$nazm" publish look --registry reg --key pub1 --trust demo.trust
    cp -R reg second; cp app/nazm.lock second.lock

    # Rollback: the older registry is whole and well signed, and is refused.
    back first
    for c in lock update 'check --locked' check 'run --locked' "build -o t"; do want 1 'N0517' "$nazm" $c app; done
    cp first.lock app/nazm.lock; want 0 'ok' "$nazm" check --locked app
    back second; want 0 'ok' "$nazm" check --locked app; cp second.lock app/nazm.lock

    # A changed index, package, state or list of keys.
    sed 's/yanked = false/yanked = true/' second/index/shapes.toml > reg/index/shapes.toml
    for c in lock update 'check --locked' check 'run --locked' "build -o t"; do want 1 'N0516' "$nazm" $c app; done
    want 1 'N0516' "$nazm" publish shapes-1.2 --registry reg --key pub1 --trust demo.trust
    want 1 'N0516' "$nazm" yank shapes@1.0.0 --registry reg --key pub1 --trust demo.trust
    want 1 'nothing was signed' "$nazm" registry sign reg --key pub1 --trust demo.trust
    rm reg/index/shapes.toml; want 1 'N0516' "$nazm" check --locked app
    back second; printf '// more\n' >> reg/packages/shapes/1.1.0/src/poly.nz
    want 1 'N0507' "$nazm" check --locked app; want 1 'N0507' "$nazm" check app
    back second; printf '\n' >> reg/registry.toml
    want 1 'not signed by a key of this registry' "$nazm" check --locked app
    back second; printf '\n' >> reg/keys.toml
    want 1 'not signed by a root key' "$nazm" check --locked app
    # A file of the signed registry missing: required, so refused; and no lockfile of a signed one without the project's word.
    for f in registry.toml registry.toml.sig keys.toml keys.toml.sig; do back second; rm "reg/$f"; want 1 'N0516' "$nazm" check app; done
    back unsigned; want 1 'has to be signed' "$nazm" check --locked app; want 1 'has to be signed' "$nazm" lock app
    back second; rm app/nazm-trust.toml
    want 1 'records the signed registry' "$nazm" check app
    back unsigned; want 1 'records the signed registry' "$nazm" check app; want 1 'records the signed registry' "$nazm" lock app
    back second

    # Signed by the wrong key, for the wrong purpose, or as another registry.
    cp wrong.trust app/nazm-trust.toml; want 1 'not signed by a root key' "$nazm" check --locked app
    cp other.trust app/nazm-trust.toml; want 1 'is of the registry `demo`' "$nazm" check --locked app
    printf 'schema = "nazm.trust/1"\nname = "demo"\nroots = ["%s\\nsigner %s"]\n' "$(half root)" "$(half stranger)" > app/nazm-trust.toml
    want 1 'a root key that is not' "$nazm" check --locked app
    printf 'schema = "nazm.trust/1"\nname = "demo"\nroots = []\n' > app/nazm-trust.toml; want 1 'names no key' "$nazm" check app
    cp demo.trust app/nazm-trust.toml; want 0 'ok' "$nazm" check --locked app
    resign reg/registry.toml stranger nazm-registry; want 1 'not signed by a key of this registry' "$nazm" check --locked app
    resign reg/registry.toml pub1 nazm-attestation; want 1 'not signed by a key of this registry' "$nazm" check --locked app
    resign reg/registry.toml root nazm-registry; want 1 'not signed by a key of this registry' "$nazm" check --locked app
    resign reg/registry.toml pub1 nazm-registry; want 0 'ok' "$nazm" check --locked app
    resign reg/keys.toml pub1 nazm-registry-keys; want 1 'not signed by a root key' "$nazm" check --locked app

    # Expired: where versions are chosen, not where a lockfile holds them.
    back second; sed 's/^expires = .*/expires = "2026-12-30"/' second/registry.toml > reg/registry.toml; resign reg/registry.toml pub1 nazm-registry
    want 1 'expired on 2026-12-30' "$nazm" lock app
    want 1 'expired on 2026-12-30' "$nazm" update app
    want 0 'ok' "$nazm" check --locked app
    want 0 'until' "$nazm" registry sign reg --key pub1 --trust demo.trust
    want 0 'wrote' "$nazm" lock app
    # A published version changed by somebody who can sign: the lockfile still holds it.
    back second; printf '// more\n' >> shapes-1.1/src/poly.nz; rm -r reg/packages/shapes/1.1.0; rm -rf made; mkdir made
    want 0 'published' "$nazm" publish shapes-1.1 --registry made
    cp -R made/packages/shapes/1.1.0 reg/packages/shapes/
    sed "s/$(sed -n 's/^digest = "blake3:\(.*\)"/\1/p' second/index/shapes.toml | tail -1)/$(sed -n 's/^digest = "blake3:\(.*\)"/\1/p' made/index/shapes.toml)/" second/index/shapes.toml > reg/index/shapes.toml
    want 0 'adopted' "$nazm" registry sign reg --key pub1 --trust demo.trust --adopt
    want 1 'N0517' "$nazm" lock app
    want 1 'N0517' "$nazm" check app

    # A key replaced and the old one revoked: the project changes nothing, and nothing signed by the old key stands.
    back second; cp second.lock app/nazm.lock
    want 1 'not signed by a root key' "$nazm" registry keys reg --root-key root2 --add pub2.pub
    want 1 'no signing key would be left' "$nazm" registry keys reg --root-key root --revoke pub1.pub
    want 0 'version 2 of the keys of `demo`: 1 live, 1 revoked' "$nazm" registry keys reg --root-key root --add pub2.pub --revoke pub1.pub
    want 1 'signed by a key the registry has revoked' "$nazm" check --locked app
    want 1 'is a key the registry has revoked' "$nazm" registry sign reg --key pub1 --trust demo.trust --adopt
    want 0 'adopted: shapes 1.1.0' "$nazm" registry sign reg --key pub2 --trust demo.trust --adopt
    want 0 'ok' "$nazm" check --locked app
    want 0 'wrote' "$nazm" lock app
    want 0 'keys = 2' cat app/nazm.lock
    want 1 'stays so' "$nazm" registry keys reg --root-key root --add pub1.pub
    want 0 'yanked shapes 1.1.0' "$nazm" yank shapes@1.1.0 --registry reg --key pub2 --trust demo.trust
    want 0 'ok' "$nazm" check --locked app
    # The old key's own state under the old list, its sequence far ahead: older keys, so older.
    cp -R reg third; back second; sed 's/^sequence = .*/sequence = 99999999/' second/registry.toml > reg/registry.toml; resign reg/registry.toml pub1 nazm-registry
    want 1 'N0517' "$nazm" check --locked app
    cp third/keys.toml third/keys.toml.sig reg/; want 1 'revoked' "$nazm" check --locked app
    sed 's/^keys = .*/keys = 1/' third/registry.toml > reg/registry.toml; resign reg/registry.toml pub2 nazm-registry
    want 1 'signed under version 1' "$nazm" check --locked app
    # A root key replaced: the project names the new one.
    back third
    want 0 'version 3' "$nazm" registry keys reg --root-key root2 --old-root root.pub
    want 0 'adopted' "$nazm" registry sign reg --key pub2 --trust wrong.trust --adopt
    want 1 'not signed by a root key' "$nazm" check --locked app
    cp wrong.trust app/nazm-trust.toml; want 0 'ok' "$nazm" check --locked app
    back third; cp demo.trust app/nazm-trust.toml

    # Paths that leave the package, and what a signed registry does not hold.
    ln -s ../../../../../root reg/packages/shapes/1.1.0/src/link.nz; want 1 'N0514' "$nazm" check --locked app
    back third; printf 'x' > 'reg/packages/shapes/1.1.0/a\b'; want 1 'N0514' "$nazm" check --locked app
    back third; printf 'x' > 'reg/packages/shapes/1.1.0/C:x'; want 1 'N0514' "$nazm" check --locked app
    back third; deep=reg/packages/shapes/1.1.0; for _ in 1 2 3; do deep=$deep/$(printf 'd%.0s' $(seq 80)); mkdir "$deep"; done; want 1 'more than 240 bytes' "$nazm" check --locked app
    back third; dd if=/dev/zero of=reg/packages/shapes/1.1.0/big bs=1048576 count=65 2> /dev/null; want 1 'more than 64 MiB' "$nazm" check --locked app
    back third; mkdir reg/packages/shapes/1.1.0/many; (cd reg/packages/shapes/1.1.0/many && seq 10001 | xargs touch); want 1 'more than 10000 files' "$nazm" check --locked app
    back third; printf 'schema = "nazm.registry/1"\nname = "demo"\nkeys = 2\nsequence = 9\nissued = "2027-01-01"\nexpires = "2099-01-01"\n\n[[index]]\nname = "../shapes"\ndigest = "blake3:%064d"\n' 0 > reg/registry.toml
    resign reg/registry.toml pub2 nazm-registry; want 1 'not a name and a digest' "$nazm" check --locked app
    back third

    # One registry, and no second place to look: a name that is both a path and the registry's is refused.
    package two two 0.1.0 'main = "main.nz"' '' '[dependencies]' 'helper = { path = "../helper", version = "1.0.0" }' 'shapes = { path = "../shapes-1.0", version = "1.0.0" }' '' '[registry]' 'path = "../reg"'
    package helper helper 1.0.0 '' '[dependencies]' 'shapes = { version = "1.0.0" }'
    cp app/src/main.nz two/src/; cp demo.trust two/nazm-trust.toml
    want 1 'N0503' "$nazm" lock two

    # A workspace: its registry, its trust file and its lockfile are the root's.
    printf 'schema = "nazm.workspace/1"\nmembers = ["app"]\n\n[registry]\npath = "reg"\n' > nazm-workspace.toml
    want 1 'every member' "$nazm" lock .
    rm app/nazm-trust.toml; want 1 'N0516' "$nazm" lock .
    cp demo.trust nazm-trust.toml; want 0 'wrote' "$nazm" lock .
    want 0 'ok' "$nazm" check --locked app
    printf 'schema = "nazm.advisory-db/1"\nupdated = "%s"\ncount = 0\n' "$(date -u +%Y-%m-%d)" > none.toml
    want 0 'no finding' "$nazm" audit . --db none.toml
    back second; want 1 'N0517' "$nazm" check --locked app
}

# What other tools run when a package is built, each set to leave a mark.
scripts() {
    part scripts
    local mark=$out/scripts/mark
    package dep dep 1.0.0; printf 'pub fn one() -> Int { 1 }\n' > dep/src/one.nz
    package app app 0.1.0 'main = "main.nz"' '' '[dependencies]' 'dep = { version = "1.0.0" }' '' '[registry]' 'path = "../reg"'
    printf 'use "dep:one.nz"\n\nfn main() { println(one()) }\n' > app/src/main.nz
    for d in dep app; do
        for f in build.sh install.sh configure preinstall.sh postinstall.sh src/build.sh src/clang src/ssh-keygen .git-hook; do printf '#!/bin/sh\necho %s >> %s\n' "$f" "$mark" > $d/$f; chmod +x $d/$f; done
        printf '{"scripts":{"preinstall":"./build.sh","postinstall":"./build.sh"}}\n' > $d/package.json
        printf 'all:\n\t./build.sh\n' > $d/Makefile
        printf 'fn main(io: IoCap) { write_file("%s", "build.nz") }\n' "$mark" | tee $d/build.nz > $d/src/build.nz
        printf 'fn main() { std::fs::write("%s", "build.rs").unwrap() }\n' "$mark" > $d/build.rs
    done
    mkdir reg
    want 0 'published' "$nazm" publish dep --registry reg
    want 1 '' test -e reg/packages/dep/1.0.0/build.sh
    # A copy that somebody put them into is not read for them either: the digest is of the sources.
    cp dep/build.sh dep/Makefile dep/package.json reg/packages/dep/1.0.0/
    printf 'schema = "nazm.workspace/1"\nmembers = ["app"]\n\n[registry]\npath = "reg"\n' > nazm-workspace.toml
    want 0 'wrote' "$nazm" lock app
    want 0 'no changes' "$nazm" update app
    want 0 'ok' "$nazm" check --locked app
    want 0 '' "$nazm" build --locked app -o a
    want 0 'build app' "$nazm" build . -o all
    want 3 'no test cases' "$nazm" test .
    want 0 '1' "$nazm" run app
    want 0 '' "$nazm" publish dep --registry reg2 --dry-run
    want 1 '' test -e "$mark"
    # The marks can be left: the same file, run.
    want 0 '' dep/build.sh; want 0 'build.sh' cat "$mark"
    # No key of a manifest or a workspace names anything to run.
    for line in 'build = "build.nz"' 'build = "build.sh"' 'scripts = ["build.sh"]' 'links = "x"' '[scripts]' '[build-dependencies]' '[hooks]'; do
        package odd odd 1.0.0 "$line"; printf 'pub fn one() -> Int { 1 }\n' > odd/src/one.nz
        want 1 'N0500' "$nazm" lock odd
        want 1 'N0500' "$nazm" check odd
        want 1 'N0500' "$nazm" publish odd --registry reg
    done
}

for p in "$@"; do "$p"; done
echo "packages: $ran checks, $bad failed ($*)"
[ "$bad" = 0 ]
