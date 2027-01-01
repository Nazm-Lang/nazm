#!/usr/bin/env python3
"""Copies the linker an archive carries for other systems' programs out of llvm-mingw's release.

    python3 -I scripts/cross-kits/lld.py TRIPLE TARBALL DEST

TARBALL is the file `LLD.txt`, beside this, names for TRIPLE; its SHA-256 must be the one there. bin/lld, the library
it needs and the licence are copied to DEST, which must not exist; nothing else is read, and nothing of it is run.
Exit 2, naming why, when TARBALL is not that file or lacks one.
"""
import hashlib
import os
import struct
import sys
import tarfile


def refuse(why):
    sys.stderr.write(f'cross-lld: {why}\n')
    sys.exit(2)


def part(data, cpu):
    """Of a universal Mach-O, the image for `cpu`; anything else as it is."""
    if data[:4] != b'\xca\xfe\xba\xbe':
        return data
    for i in range(struct.unpack('>I', data[4:8])[0]):
        kind, _, at, size, _ = struct.unpack('>5I', data[8 + 20 * i:28 + 20 * i])
        if kind == cpu:
            return data[at:at + size]
    refuse('the universal file has no image for this processor')


if len(sys.argv) != 4:
    refuse('usage: lld.py TRIPLE TARBALL DEST')
triple, source, dest = sys.argv[1:]
with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'LLD.txt'), encoding='utf-8') as f:
    rows = {w[0]: w[1:] for w in map(str.split, f) if len(w) == 4 and w[0] != '#'}
if triple not in rows:
    refuse(f'no linker is listed for {triple}')
name, sha256, library = rows[triple]
if os.path.lexists(dest):
    refuse(f'{dest} is there already')
try:
    opened = open(source, 'rb')
except OSError as e:
    refuse(f'{source}: {e.strerror}')
# Digested and read through one open file, so what is copied is what was checked.
with opened as f:
    digest = hashlib.sha256()
    for block in iter(lambda: f.read(1 << 20), b''):
        digest.update(block)
    if digest.hexdigest() != sha256:
        refuse(f"{source} has the SHA-256 {digest.hexdigest()}, not {name}'s {sha256}")
    f.seek(0)
    top = name.removesuffix('.tar.xz') + '/'
    want = {top + 'bin/lld': 'bin/lld', top + library: library, top + 'LICENSE.TXT': 'LICENSE.TXT'}
    with tarfile.open(fileobj=f, mode='r|xz') as t:
        for entry in t:
            to = want.get(entry.name)
            if to is None:
                continue
            if not entry.isreg():
                refuse(f'{entry.name} is not a file')
            del want[entry.name]
            to = os.path.join(dest, *to.split('/'))
            os.makedirs(os.path.dirname(to), exist_ok=True)
            with open(to, 'xb') as out:
                out.write(part(t.extractfile(entry).read(), 0x01000007 if triple.startswith('x86_64') else 0x0100000c))
            os.chmod(to, 0o644 if to.endswith('.TXT') else 0o755)
    if want:
        refuse(f'{source} holds no file {sorted(want)[0]}')
