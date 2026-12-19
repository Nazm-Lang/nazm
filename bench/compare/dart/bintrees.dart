class Node {
  final Node? left, right;
  Node(this.left, this.right);
}

Node make(int depth) =>
    depth > 0 ? Node(make(depth - 1), make(depth - 1)) : Node(null, null);

int check(Node n) => n.left == null ? 1 : 1 + check(n.left!) + check(n.right!);

void main(List<String> args) {
  const minDepth = 4;
  var maxDepth = args.isNotEmpty ? int.parse(args[0]) : 10;
  if (maxDepth < minDepth + 2) maxDepth = minDepth + 2;
  final stretch = maxDepth + 1;
  print('stretch tree of depth $stretch\t check: ${check(make(stretch))}');
  final longLived = make(maxDepth);
  for (var d = minDepth; d <= maxDepth; d += 2) {
    final iterations = 1 << (maxDepth - d + minDepth);
    var total = 0;
    for (var i = 0; i < iterations; i++) {
      total += check(make(d));
    }
    print('$iterations\t trees of depth $d\t check: $total');
  }
  print('long lived tree of depth $maxDepth\t check: ${check(longLived)}');
}
