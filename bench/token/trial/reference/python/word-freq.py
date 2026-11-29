import re
import sys

data = sys.stdin.read()
counts = {}
for w in re.findall(r"[A-Za-z]+", data):
    w = w.lower()
    counts[w] = counts.get(w, 0) + 1
for w, n in sorted(counts.items(), key=lambda kv: (-kv[1], kv[0])):
    print(w, n)
