#!/usr/bin/env python3
"""The reads the borrow pass takes and leaves (`toolchain/pipeline/borrows.nz`), from a program's MIR:

    pipeline --moves --borrows mir CORE.json | python3 toolchain/pipeline/tests/borrowed.py

One line for each function that reads a payload or a box: its name, then each read in order as the
local's name (a temporary's as `_`) and `borrowed` or `owned`. A payload or a box's value that owns
nothing is always `owned`: there is no reference to save."""
import json
import re
import sys

for f in json.load(sys.stdin)["functions"]:
    names = {x["local"]: x["name"] if x["origin"].startswith("binding") else "_" for x in f["locals"]}
    reads = []
    for b in f["blocks"]:
        for s in b["stmts"]:
            m = re.match(r"(_\d+) = (borrow payload|payload|box_get_borrow|box_get)\b", s)
            if m:
                what = "payload" if "payload" in m[2] else "box_get"
                reads.append(f"{what} {names[m[1]]} {'borrowed' if 'borrow' in m[2] else 'owned'}")
    if reads:
        print(f"{f['name']}: {', '.join(reads)}")
