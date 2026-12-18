import std/[os, strutils]

type
  Node = ref object
    left, right: Node

proc make(depth: int): Node =
  if depth > 0: Node(left: make(depth - 1), right: make(depth - 1)) else: Node()

proc check(n: Node): int =
  if n.left != nil: 1 + check(n.left) + check(n.right) else: 1

let minDepth = 4
let maxDepth = max(if paramCount() > 0: parseInt(paramStr(1)) else: 10, minDepth + 2)
let stretch = maxDepth + 1
echo "stretch tree of depth ", stretch, "\t check: ", check(make(stretch))
let longLived = make(maxDepth)
for d in countup(minDepth, maxDepth, 2):
  let iterations = 1 shl (maxDepth - d + minDepth)
  var total = 0
  for _ in 1 .. iterations:
    total += check(make(d))
  echo iterations, "\t trees of depth ", d, "\t check: ", total
echo "long lived tree of depth ", maxDepth, "\t check: ", check(longLived)
