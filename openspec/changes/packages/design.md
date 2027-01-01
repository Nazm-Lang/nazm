# Design: packages

New facts live in new files. The manifest and the index are read strictly (`stability.md`), so a new key in either would be
refused by every `nazm` already released, and by the frozen seed that the tools are compared with.

## A. Workspaces
```toml
schema = "nazm.workspace/1"
members = ["app", "libs/geo"]

[registry]              # optional; stands for every member's own
path = "../registry"
```
1. **The file** is `nazm-workspace.toml` at the root. `nazm.lock` stands beside it and is `nazm.lock/1` or `/2` as before.
2. **Members are listed**, one by one. No patterns: what is built does not depend on what lies in a directory.
3. **A member is inside the root.** An absolute path, a `..`, or a path whose real place is outside (a link) is `N0515`.
   So are a directory listed twice, two names for one directory, an empty list and a member without a manifest. Two
   members of one name are `N0503`, as two packages of one name always were. The root itself is no package, and a member
   has no `nazm-trust.toml`: the one beside the workspace's file is for all.
4. **One resolution.** Every member is a root of one graph: one version of each package for the whole workspace.
5. **A member by its own path** (`nazm build libs/geo`) is held to the workspace's lockfile and registry. A member is found by
   looking upward for a workspace that lists it; one that does not list it is not looked at, so a project is never
   changed by a file above it that does not name it.
6. **Commands.** `check`, `build`, `run` and `test` take the workspace's directory. `--member NAME` chooses, and may be given
   again. Without it `check` and `test` take every member, `build` every member with a `main`, and `run` the one member with
   a `main`, or refuses and names them. Each member is done in name order, in a `nazm` of its own, and the first status
   that is not 0 is the answer after all have run. `-o` of a workspace build is a directory; each program has its
   package's name.

Cargo is the model for the shared lockfile and the member list (<https://doc.rust-lang.org/cargo/reference/workspaces.html>).
Left out: patterns, inherited keys, default members.

## B. Advisories
```toml
schema = "nazm.advisory-db/1"
updated = "2027-01-01"
count = 1                                 # how many follow: a file cut short is seen

[[advisory]]
id = "NZSEC-2027-1"
package = "shapes"
severity = "high"                         # low, medium, high, critical
title = "a polygon with no points reads past its end"
affected = [">=1.0.0, <1.2.3", "=2.0.0"]  # any of them; within one, all
fixed = ["1.2.3"]                         # may be empty
url = "https://example.invalid/1"         # optional
withdrawn = false                         # optional
```
1. **One file**, `advisories.toml`, or a directory that holds it. Half a directory of files would look like a clean answer.
2. **`nazm audit DIR --db PATH`** first holds the lockfile to the project, as `--locked` does: an answer about another set of
   packages is no answer. Then each locked package is matched by name and version. A path package is matched too: a
   copy in the repository has the same defect.
3. **Statuses.** 0: checked, and nothing found. 1: a finding, or a database or lockfile that is not valid. 3: a database
   that is not there or cannot be read. Every failure says "nothing was checked".
4. **Stale.** `updated` more than `--max-age DAYS` ago (30 unless given), or more than a day ahead, is a refusal.
5. **`--ignore ID`** lets one advisory pass; the finding is still printed, as ignored. An ID the database does not hold is
   refused, so a mistyped one does not go unseen.
6. **`--json`** is one `nazm.audit/1` object, on failure too, with `status` `clean`, `findings` or `not_checked`.

## C. Signatures
Three files in a registry, one in a project:

| File | Schema | Signed by | Says |
| --- | --- | --- | --- |
| `keys.toml`, `keys.toml.sig` | `nazm.registry-keys/1` | a root key | the registry's name, a version, the signing keys, which are revoked |
| `registry.toml`, `registry.toml.sig` | `nazm.registry/1` | a signing key | the keys' version, a sequence, issued, expires, every index file's digest |
| `index/NAME.toml` | `nazm.registry-index/1` | covered by `registry.toml` | every version's digest, and whether it is yanked |
| project: `nazm-trust.toml` | `nazm.trust/1` | nobody: it is the project's own | the registry's name and its root keys |

1. **Who signs.** The registry's operator. Root keys are kept offline and sign only the list of signing keys; a signing key
   signs the state after each publish and yank. A package's author does not sign: see *Not covered*.
2. **Which keys.** OpenSSH keys (`ssh-ed25519`, `sk-ssh-ed25519@openssh.com`) and `ssh-keygen -Y`, as `nazm attest` does, in the
   namespaces `nazm-registry-keys` and `nazm-registry`, so no signature made for one purpose serves another.
3. **A key replaced or revoked.** `nazm registry keys REG --root-key KEY --add NEW.pub --revoke OLD.pub` writes the next version,
   and the state is signed again with a live key. The state covers everything, so nothing signed by the old key is
   left in force. Projects change nothing. A root key is replaced by editing `nazm-trust.toml`, which may name several; `--old-root` signs the list with the new one.
4. **When it is required.** Where the project, or its workspace, has a `nazm-trust.toml`. Every command that reads the registry
   then checks it first. Without the file, a local registry is read as before; but one that is signed is refused
   until the project names its keys, since reading it unchecked would look like checking.
5. **Checked offline:** both signatures, the names, that the signing key is live, each index file's digest, each package's
   digest, and the lockfile's record. The network is never needed for it.
6. **Rollback.** `nazm.lock/3` records the registry's name, keys' version and sequence. A registry older than that is `N0517`, for
   `nazm lock` as for `--locked`. A newer keys' version outranks any sequence, so a stolen key that signed a huge
   sequence is undone by revoking it. A locked version whose digest the index has changed is `N0517` too.
7. **A withheld update.** `registry.toml` expires (90 days unless given). Where versions are chosen (`lock`, `update`) an expired
   state is refused. A build from a lockfile does not ask: its packages are held by digest, and an old release must build.
8. **Publishing into a signed registry** needs `--key` and `--trust`. The registry is checked as a project checks it before
   anything is signed: else whoever can write the host would have his change signed by the next publish. A state that does
   not verify (a publish cut short, a key just revoked) is signed only with `nazm registry sign --adopt`, which lists
   every version it signs for. Its sequence starts again at 1 then; only a later version of the keys makes that newer.
9. **Limits**, for a signed registry: 1 MiB an index, 8 MiB `registry.toml`, 10,000 files and 64 MiB a package, 240 bytes a path;
   no `\`, `:` or control character in a path. Names, versions and links were held already (`N0500`, `N0512`, `N0514`).

**Names.** One build has one registry, and a dependency says by its form whether it is a path or the registry's; there is no
second place to look, so a public package cannot stand in for a private one. A name that is both is `N0503`. The
registry's name is signed, so one registry cannot be served as another. Against look-alikes a signed registry refuses to
publish a new name that differs from one it holds only by `-` or `_`, or by `0` for `o` or `1` for `l`.

**Yanking** is as before: an entry of the index, so it is signed. It never removes a copy.

**The front end** (`compiler/`) reads no registry. `check`, `build` and `run` resolve and verify first (`held.nz`), and hand it the
packages that passed. A command that does not do so refuses a registry dependency by name, as all did.

## D. The registry online
```text
BASE/keys.toml  keys.toml.sig  registry.toml  registry.toml.sig     revalidated at each `lock` and `update`
BASE/objects/HEX                                                    an index file or a package, by its BLAKE3: never changes
```
1. Any HTTPS file host serves it. `objects` can be cached for ever. A client that meets a new state and an old file sees a
   digest that does not match, never a mixture.
2. **A package's archive is the text its digest is taken over** (`nazm.package-digest/1`): the manifest, then each path, length
   and bytes. The file's BLAKE3 is the package's digest, and the format has no links, modes or compression to abuse.
3. An online registry is always signed: no `nazm-trust.toml`, no use. Plain HTTP only to this machine.
4. `[registry] path` cannot name it without a new manifest key, which released toolchains refuse. It goes in `nazm-trust.toml` as
   `url`.
5. **One command fetches:** `nazm registry fetch` fills the directory `[registry]` names, in a local registry's layout, and the checks
   of C read that. `lock`, `update` and builds stay offline. It fetches each index the project can reach and every version a requirement
   allows, which is more than one answer needs and enough for any. The four signed files are checked first and put in place
   last, so a fetch cut short leaves a copy that is refused and then mended.
6. **The copy does not go back** to an older state than it holds, lockfile or none. `fetch` writes only in a directory it made.
7. **`curl`** carries the bytes: no redirection, no settings of the user's, limits on size and time.
8. `nazm registry export` writes the files. Objects are written before the state that names them.

## Compared
- **Cargo:** an index of one file a package, with checksums, `yanked` the only thing that changes
  (<https://doc.rust-lang.org/cargo/reference/registry-index.html>). The index is trusted because of HTTPS. Here it is signed.
- **Go:** a global log of checksums, so that everyone is given the same bytes, and a client that checks the log only grows
  (<https://go.dev/design/25530-sumdb>, <https://go.dev/ref/mod#checksum-database>). That needs a server which answers proofs.
  It is the better answer to a registry that lies to one client only.
- **npm:** the registry signs name, version and digest (<https://docs.npmjs.com/about-registry-signatures>), and provenance links a
  package to its source and build through Sigstore (<https://docs.npmjs.com/generating-provenance-statements>). It needs accounts
  and services. `nazm attest` makes such a statement locally; a registry could carry it later.
- **TUF:** four roles, thresholds, versions against rollback, expiry against a freeze
  (<https://theupdateframework.github.io/specification/latest/>). C is its root and snapshot roles with one signature each.

## Not covered
- A registry operator, or a live signing key, that signs a bad package. Authors do not sign, so nothing else would show it.
- Different signed states shown to different people. Only a public log shows that.
- The first use: without a lockfile any unexpired state is accepted.
- A root key stolen: there is no threshold, and each project must edit its file.
- Someone who can edit the project itself, `nazm-trust.toml` or the lockfile; or the `ssh-keygen` on `PATH`.
- A copy changed between the check and the compiler's read of it, by someone who can write the registry's directory.
- What a package does when the program runs. `--sandbox` limits that.

## E. No code at build or install
A package is its manifest and its `.nz` files. No key names a command, no file is run, a compile-time evaluation holds no
capability, and a published copy holds only those files. The test builds and locks a package full of things that other
tools would run, with every one of them set to leave a mark, and looks for the marks.
