#!/usr/bin/env python3
"""Copies the C compiler driver and linker of the Windows archive out of llvm-mingw's release.

    python3 -I scripts/windows-cc/copy.py ZIP DEST

ZIP is the file `FILES.txt`, beside this, names; its SHA-256 must be the one there. Each `file` line is copied to
DEST/PATH, and LICENSES.txt beside them; nothing else in ZIP is read, and nothing of it is run. DEST must not exist.
Exit 2, naming why, when ZIP is not that file or lacks one.
"""
import hashlib
import os
import stat
import sys
import zipfile


def refuse(why):
    sys.stderr.write(f'windows-cc: {why}\n')
    sys.exit(2)


if len(sys.argv) != 3:
    refuse('usage: copy.py ZIP DEST')
source, dest = sys.argv[1:]
here = os.path.dirname(os.path.abspath(__file__))
told, files = {}, []
with open(os.path.join(here, 'FILES.txt'), encoding='utf-8') as f:
    for line in f:
        words = line.split()
        if not words or words[0].startswith('#'):
            continue
        if words[0] == 'file':
            files.append(words[1])
        else:
            told[words[0]] = words[1]
if os.path.exists(dest):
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
    if digest.hexdigest() != told['sha256']:
        refuse(f"{source} has the SHA-256 {digest.hexdigest()}, not {told['archive']}'s {told['sha256']}")
    f.seek(0)
    top = told['archive'].removesuffix('.zip') + '/'
    with zipfile.ZipFile(f) as z:
        held = {i.filename: i for i in z.infolist()}
        for path in files:
            entry = held.get(top + path)
            if entry is None or entry.is_dir() or stat.S_ISLNK(entry.external_attr >> 16):
                refuse(f'{source} holds no file {path}')
            to = os.path.join(dest, *path.split('/'))
            os.makedirs(os.path.dirname(to), exist_ok=True)
            with open(to, 'xb') as out:
                out.write(z.read(entry))
            os.chmod(to, 0o755 if path.endswith('.exe') else 0o644)
with open(os.path.join(here, 'LICENSES.txt'), 'rb') as f, open(os.path.join(dest, 'LICENSES.txt'), 'xb') as out:
    out.write(f.read())
