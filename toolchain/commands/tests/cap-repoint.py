#!/usr/bin/env python3
"""Takes the toolchain's own built-ins and type names out of `nazm capabilities` (text or `--json`) so what is
left can be compared byte for byte with the frozen seed's (supervision, 0.12.0): the sixteen of `bi_own_rows`
in `compiler/builtins.nz` and the types `TaskHandle` and `TaskStart`. The text's table is padded to its longest
signature, so it is padded again to the seed's. The line on traits is put back to the seed's. Prints the answer unchanged when it does not list all sixteen
(so the comparison then differs: the table must list them).

    cap-repoint.py REPO_ROOT < got > repointed
"""
import json
import re
import sys

root = sys.argv[1]
names = []
with open(root + '/compiler/builtins.nz') as src:
    on = False
    for line in src:
        if line.startswith('fn bi_own_rows'):
            on = True
        elif on and line.startswith('}'):
            break
        elif on and 'strs_push(s, "' in line:
            names.append(line.split('"')[1].split('|')[0])
own_types = ['TaskHandle', 'TaskStart']
data = sys.stdin.read()
# What the seed says of traits (`gen-capdata.py`).
data = data.replace('nominal; `dyn Trait` for a value of any of them (0.14), a trait alone is no type (N0607)',
                    'nominal and static, no trait objects (N0607)')
try:
    if data.startswith('{'):
        doc = json.loads(data)
        kept = [b for b in doc['builtins'] if b['name'] not in names]
        if len(doc['builtins']) - len(kept) != len(names) or doc['types'][-2:] != own_types:
            raise ValueError
        doc['builtins'] = kept
        doc['types'] = doc['types'][:-2]
        out = json.dumps(doc, separators=(',', ':'), ensure_ascii=False) + '\n'
    else:
        lines = data[:-1].split('\n')
        head = [i for i, l in enumerate(lines) if l.startswith('  built-ins ')][0]
        if not lines[3].endswith(', ' + ', '.join(own_types)):
            raise ValueError
        lines[3] = lines[3][:-len(', ' + ', '.join(own_types))]
        rows = [re.match(r'^  (\S.*?\)(?: -> \S.*?)?) +yes    yes  $', l).group(1) for l in lines[head + 1:]]
        kept = [r for r in rows if r.split('(')[0] not in names]
        if len(rows) - len(kept) != len(names):
            raise ValueError
        w = max(len(r) for r in kept)
        lines[head] = '  ' + 'built-ins'.ljust(w) + '  run    build'
        lines[head + 1:] = ['  ' + r.ljust(w) + '  yes    yes  ' for r in kept]
        out = '\n'.join(lines) + '\n'
except (ValueError, AttributeError, IndexError, KeyError):
    out = data
sys.stdout.write(out)
