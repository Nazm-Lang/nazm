class Node {
  var left, right: owned Node?;
}

proc make(d: int): owned Node {
  if d > 0 then
    return new Node(make(d - 1), make(d - 1));
  return new Node(nil, nil);
}

proc check(n: borrowed Node): int {
  if n.left == nil then return 1;
  return 1 + check(n.left!) + check(n.right!);
}

proc main(args: [] string) {
  const depth = if args.size > 1 then args[1]: int else 10;
  const minDepth = 4;
  const maxDepth = max(depth, minDepth + 2);
  const stretch = maxDepth + 1;
  {
    const s = make(stretch);
    writef("stretch tree of depth %i\t check: %i\n", stretch, check(s));
  }
  const longLived = make(maxDepth);
  for d in minDepth..maxDepth by 2 {
    const iterations = 1 << (maxDepth - d + minDepth);
    var total = 0;
    for 1..iterations do total += check(make(d));
    writef("%i\t trees of depth %i\t check: %i\n", iterations, d, total);
  }
  writef("long lived tree of depth %i\t check: %i\n", maxDepth, check(longLived));
}
