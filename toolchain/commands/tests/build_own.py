#!/usr/bin/env python3
"""Whether a command line's difference in build.sh's args part is the toolchain's own.

    build_own.py W LINE IDENTITY_REF IDENTITY_GEN

W holds what both sides did (ref.*.1, gen.*.1 and the files in W/ref and W/gen); IDENTITY_* is the directory
build.sh made for each side before the args part: `runtime build --out idrt` (its manifest) and
`build --provenance id.json` (its semantic epoch). The frozen seed's identity is its runtime ABI (51), that
runtime's digests and its semantic epoch (91); the toolchain's has moved past it (small-object-allocator 5.1
and supervision Q1-Q6, decided 2026-11-28 and 2026-11-29). A difference is the toolchain's own only when one
of these holds, checked here, never assumed:

  - each side's identity, and nothing else, differs: every text the two wrote (standard output and error, and
    every JSON file) is the same once each side's own ABI, epoch and runtime digests are replaced by the same
    placeholder, at the keys and in the sentences that carry them; a runtime archive differs only beside a
    manifest that is the same so; and an object or a unit's text differs only when it is one made with the
    runtime (never the program's own `m0`, `m1`, ...), every other file being checked as itself;
  - the toolchain refuses the seed's runtime artifact by name: its one line is exactly "the runtime is ABI
    revision S, and this compiler's is O", with S the artifact's revision and O its own;
  - WASI: the seed has no linker for `wasm32-wasip1` and says so, and the toolchain links `a.wasm` and `wasi.mjs`.

Prints the reason and exits 0 when it is the toolchain's own; exits 3 when everything else is the same and only
a linked executable or the build report's unit counts differ (build.sh then asks a probe build whether the
Nazm side has a box unit); exits 1 otherwise.
"""
import json
import os
import re
import sys

W, LINE, IREF, IGEN = sys.argv[1:5]


def identity(d):
    rt = json.load(open(os.path.join(d, "idrt", "nazm-runtime.json")))
    prov = json.load(open(os.path.join(d, "id.json")))
    epoch = None

    def find(o):
        nonlocal epoch
        if isinstance(o, dict):
            for k, v in o.items():
                if k == "semantic_epoch":
                    epoch = v
                find(v)
        elif isinstance(o, list):
            for v in o:
                find(v)

    find(prov)
    digests = {rt["runtime"], rt["text"], rt["archive"]}
    return {"abi": int(rt["abi"]), "epoch": int(epoch), "digests": digests}


ID = {"ref": identity(IREF), "gen": identity(IGEN)}
if ID["ref"]["abi"] == ID["gen"]["abi"] and ID["ref"]["epoch"] == ID["gen"]["epoch"]:
    sys.exit(1)  # nothing has moved: no difference is the toolchain's own


def read(p):
    try:
        return open(p, "rb").read()
    except OSError:
        return None


def norm_text(s, side):
    i = ID[side]
    for d in i["digests"]:
        s = s.replace("blake3:" + d, "@RT@").replace(d, "@RT@")
    for pat, val in (
        (r"(ABI revision )(\d+)", i["abi"]),
        (r"(this compiler's is )(\d+)", i["abi"]),
        (r'("abi_revision"\s*:\s*)(\d+)', i["abi"]),
        (r'("abi"\s*:\s*)(\d+)', i["abi"]),
        (r"(abi-)(\d+)", i["abi"]),
        (r'("semantic_epoch"\s*:\s*)(\d+)', i["epoch"]),
        (r'("name"\s*:\s*"nazm:semantic_epoch"\s*,\s*"value"\s*:\s*")(\d+)', i["epoch"]),
    ):
        s = re.sub(pat, lambda m: m.group(1) + ("@ID@" if int(m.group(2)) == val else m.group(2)), s)
    return s


def norm_manifest(s, side):
    """A runtime manifest: its archive, text and runtime digests are the target's, so they are placeholders on
    both sides; its ABI must be the side's own."""
    o = json.loads(s)
    if int(o.get("abi", -1)) != ID[side]["abi"]:
        return None
    for k in ("abi", "archive", "text", "runtime"):
        if k in o:
            o[k] = "@ID@"
    return json.dumps(o, sort_keys=True)


def same_text(a, b, name=""):
    if a is None or b is None:
        return a is b
    try:
        ta, tb = a.decode(), b.decode()
    except UnicodeDecodeError:
        return False
    if name == "nazm-runtime.json":
        return norm_manifest(ta, "ref") is not None and norm_manifest(ta, "ref") == norm_manifest(tb, "gen")
    return norm_text(ta, "ref") == norm_text(tb, "gen")


def status(side):
    return int(read(os.path.join(W, side + ".status.1")).decode().strip())


def err(side):
    return read(os.path.join(W, side + ".err.1")).decode(errors="replace").strip()


rs, gs = status("ref"), status("gen")

# The toolchain refuses the seed's runtime artifact by name.
m = re.fullmatch(r"nazm: the runtime is ABI revision (\d+), and this compiler's is (\d+)", err("gen"))
if gs == 1 and m and ("--runtime" in LINE or "runtime verify" in LINE):
    s, o = int(m.group(1)), int(m.group(2))
    if o == ID["gen"]["abi"] and s != o and s in (ID["ref"]["abi"], 9999):
        print(f"the seed's runtime artifact (ABI {s}) refused by the toolchain (ABI {o})")
        sys.exit(0)

# WASI: linked by the toolchain, not by the seed.
if "--target wasm32-wasip1" in LINE and rs == 4 and gs == 0 and "no linker for `wasm32-wasip1`" in err("ref"):
    made = sorted(set(os.listdir(os.path.join(W, "gen"))) - set(os.listdir(os.path.join(W, "ref"))))
    if made == ["a.wasm", "wasi.mjs"]:
        print("WASI linked by the toolchain (the seed has no linker for it)")
        sys.exit(0)

if rs != gs:
    sys.exit(1)

box = False  # only a linked executable or the report's unit counts differ
for x in ("out", "err"):
    a, b = read(os.path.join(W, f"ref.{x}.1")), read(os.path.join(W, f"gen.{x}.1"))
    if not same_text(a, b):
        units = re.compile(r'"(units|compiled|stored|reused)":\d+')
        if a is not None and b is not None and units.sub("", norm_text(a.decode(), "ref")) == units.sub("", norm_text(b.decode(), "gen")):
            box = True
            continue
        sys.exit(1)

# A unit made with the runtime (the runtime, its switch, stack and allocator, the init and the entry), never
# one of the program's own (`m0`, `m1`, ...).
runtime_units = re.compile(r"^(?:[0-9]+-(?!m[0-9]+\.)[a-z]+\.(?:o|obj)|[^/]+\.(?!m[0-9]+\.)[a-z]+\.ll)$")


def entries(d):
    """The regular files and the directories under d, by their paths below it."""
    fs, ds = set(), set()
    for root, dirs, files in os.walk(d):
        rel = os.path.relpath(root, d)
        ds.update(os.path.normpath(os.path.join(rel, x)) for x in dirs)
        fs.update(os.path.normpath(os.path.join(rel, x)) for x in files)
    return fs, ds


rf, rd = entries(os.path.join(W, "ref"))
gf, gd = entries(os.path.join(W, "gen"))
if rf != gf or rd != gd:
    sys.exit(1)
differs = sorted(f for f in rf if read(os.path.join(W, "ref", f)) != read(os.path.join(W, "gen", f)))
for f in differs:
    a, b = read(os.path.join(W, "ref", f)), read(os.path.join(W, "gen", f))
    name = os.path.basename(f)
    if name.endswith((".o", ".obj", ".ll")):
        if not runtime_units.search(name):
            sys.exit(1)
        continue  # a runtime unit: every other object is checked as a file of its own
    if name == "libnazmrt.a":
        here = os.path.dirname(f)
        if same_text(read(os.path.join(W, "ref", here, "nazm-runtime.json")),
                     read(os.path.join(W, "gen", here, "nazm-runtime.json")), "nazm-runtime.json"):
            continue
        sys.exit(1)
    if same_text(a, b, name):
        continue
    if name in ("x", "prog"):
        box = True
        continue
    sys.exit(1)
if box:
    sys.exit(3)
print(f"the toolchain's identity (ABI {ID['gen']['abi']}, epoch {ID['gen']['epoch']}) where the seed's is "
      f"(ABI {ID['ref']['abi']}, epoch {ID['ref']['epoch']})")
sys.exit(0)
