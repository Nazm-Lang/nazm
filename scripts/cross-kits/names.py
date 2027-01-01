#!/usr/bin/env python3
"""Writes the names and versions of a Linux C library (openspec/changes/cross-build, D1).

    python3 -I scripts/cross-kits/names.py NM DIR > linux-ARCH.txt

NM is an `llvm-nm`; DIR holds libc.so.6, libm.so.6, libpthread.so.0, libdl.so.2 and libgcc_s.so.1 of the oldest glibc to
support. Run once, when that choice changes: the text is in the repository, and nothing else of those files is. Each
line is a name's library, the name, its default version, and `f`, or for data `o SIZE` or `t SIZE` (thread-local).
"""
import os
import re
import subprocess
import sys

nm, directory = sys.argv[1:]
for lib in ('libc.so.6', 'libm.so.6', 'libpthread.so.0', 'libdl.so.2', 'libgcc_s.so.1'):
    path = os.path.join(directory, lib)
    seen = {}
    for line in subprocess.run([nm, '-D', '-S', '--defined-only', path], check=True, capture_output=True, text=True).stdout.splitlines():
        words = line.split()
        name, kind, size = words[-1], words[-2], words[1] if len(words) == 4 else '0'
        found = re.fullmatch(r'([A-Za-z_][\w$.]*)@@((?:GLIBC|GCC)_[0-9.]+)', name)
        if not found or kind == 'A':
            continue
        what = 'f' if kind in 'TtWwi' else ('t' if kind in 'Dd' and found[1] in ('errno', 'h_errno', '__resp') else 'o') + f' {int(size, 16)}'
        if kind in 'Vv':
            what = f'o {int(size, 16)}'
        seen[found[1]] = (found[2], what)
    for name in sorted(seen):
        print(lib, name, *seen[name])
