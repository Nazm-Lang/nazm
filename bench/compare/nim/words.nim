import std/[os, strutils, tables, algorithm]

var counts = initCountTable[string]()
for w in readFile(paramStr(1)).splitWhitespace:
  counts.inc w
var all: seq[(string, int)]
for w, n in counts:
  all.add (w, n)
all.sort proc (a, b: (string, int)): int =
  if a[1] != b[1]: cmp(b[1], a[1]) else: cmp(a[0], b[0])
echo counts.len
for i in 0 ..< 10:
  echo all[i][0], " ", all[i][1]
