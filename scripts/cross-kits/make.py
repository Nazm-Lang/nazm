#!/usr/bin/env python3
"""Makes the kits `nazm build --target T` links with on another system (openspec/changes/cross-build).

    python3 -I scripts/cross-kits/make.py CLANG LLD OUT [--windows CC]

CLANG assembles and LLD (an `ld.lld`) links the Linux kits' stand-ins: shared objects that hold names and versions and no
code. CC is the folder scripts/windows-cc/copy.py made, whose libraries are the Windows kit; without it there is none.
OUT, which must not exist, gets a folder for each target, and in each `kit.txt`: the digest of every file.
"""
import hashlib
import os
import re
import shutil
import subprocess
import sys

here = os.path.dirname(os.path.abspath(__file__))


def refuse(why):
    sys.stderr.write(f'cross-kits: {why}\n')
    sys.exit(2)


def run(*args):
    done = subprocess.run(args, capture_output=True, text=True)
    if done.returncode:
        refuse(f'{os.path.basename(args[0])}: {done.stderr.strip()[:600]}')


def linux(clang, lld, arch, out):
    target = f'{arch}-unknown-linux-gnu'
    mark, machine = ('%', 'aarch64linux') if arch == 'aarch64' else ('@', 'elf_x86_64')
    libraries = {}
    with open(os.path.join(here, f'linux-{arch}.txt'), encoding='utf-8') as f:
        for line in f:
            lib, name, version, *what = line.split()
            libraries.setdefault(lib, []).append((name, version, what))
    os.mkdir(out)
    work = out + '.work'
    os.mkdir(work)
    run(clang, '-target', target, '-c', os.path.join(here, f'start-linux-{arch}.s'), '-o', os.path.join(out, 'start.o'))
    for lib, names in libraries.items():
        text, versions = [], {}
        for name, version, what in names:
            versions.setdefault(version, []).append(name)
            kind = {'f': 'function', 'o': 'object', 't': 'tls_object'}[what[0]]
            size = what[1] if len(what) > 1 else '1'
            section = {'f': '.text', 'o': '.data', 't': f'.section .tdata,"awT",{mark}progbits'}[what[0]]
            text.append(f'{section}\n.globl {name}\n.type {name},{mark}{kind}\n.size {name},{size}\n{name}: .zero {max(int(size), 1)}\n')
        text.append(f'.section .note.GNU-stack,"",{mark}progbits\n')
        order = sorted(versions, key=lambda v: (v.split('_')[0], [int(n) for n in re.findall(r'\d+', v)]))
        script = [f'{v} {{ global: {" ".join(n + ";" for n in versions[v])}{" local: *;" if v == order[0] else ""} }};' for v in order]
        base = os.path.join(work, lib)
        with open(base + '.s', 'w', encoding='utf-8') as f:
            f.write(''.join(text))
        with open(base + '.map', 'w', encoding='utf-8') as f:
            f.write('\n'.join(script) + '\n')
        run(clang, '-target', target, '-c', base + '.s', '-o', base + '.o')
        run(lld, '-m', machine, '-shared', '-s', '--build-id=none', '-soname', lib, '--version-script', base + '.map', '-o', os.path.join(out, lib), base + '.o')
    shutil.rmtree(work)


def macos(arch, out):
    name = 'arm64' if arch == 'aarch64' else arch
    with open(os.path.join(here, 'macos.txt'), encoding='utf-8') as f:
        names = [line.split()[0] for line in f if line.strip() and not line.startswith('#') and arch in (line.split() + [arch])[1]]
    os.mkdir(out)
    with open(os.path.join(out, 'libSystem.tbd'), 'w', encoding='utf-8') as f:
        f.write(f"--- !tapi-tbd\ntbd-version: 4\ntargets: [ {name}-macos ]\ninstall-name: '/usr/lib/libSystem.B.dylib'\ncurrent-version: 1\n"
                f"exports:\n  - targets: [ {name}-macos ]\n    symbols: [ {', '.join(names)} ]\n...\n")


def windows(cc, out):
    os.mkdir(out)
    found = []
    for top, _, files in os.walk(cc):
        found += [os.path.join(top, f) for f in files if f.endswith(('.a', '.o')) or f == 'LICENSES.txt']
    if not found:
        refuse(f'{cc} holds no library')
    for f in sorted(found):
        to = os.path.join(out, os.path.basename(f))
        if os.path.exists(to):
            refuse(f'two libraries are named {os.path.basename(f)}')
        shutil.copyfile(f, to)


args = sys.argv[1:]
cc = None
if len(args) == 5 and args[3] == '--windows':
    cc = args[4]
elif len(args) != 3:
    refuse('usage: make.py CLANG LLD OUT [--windows CC]')
clang, lld, out = args[:3]
if os.path.exists(out):
    refuse(f'{out} is there already')
os.makedirs(out)
for arch in ('aarch64', 'x86_64'):
    linux(clang, lld, arch, os.path.join(out, f'{arch}-unknown-linux-gnu'))
    macos(arch, os.path.join(out, f'{arch}-apple-darwin'))
if cc:
    windows(cc, os.path.join(out, 'x86_64-pc-windows-gnu'))
for target in sorted(os.listdir(out)):
    folder = os.path.join(out, target)
    lines = ['schema nazm.cross-kit/1', f'target {target}']
    for f in sorted(os.listdir(folder)):
        with open(os.path.join(folder, f), 'rb') as held:
            lines.append(f'file {hashlib.sha256(held.read()).hexdigest()} {f}')
    with open(os.path.join(folder, 'kit.txt'), 'w', encoding='utf-8') as f:
        f.write('\n'.join(lines) + '\n')
