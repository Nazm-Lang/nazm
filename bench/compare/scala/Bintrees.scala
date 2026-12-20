final class Node(val left: Node | Null, val right: Node | Null)

def make(depth: Int): Node =
  if depth > 0 then Node(make(depth - 1), make(depth - 1)) else Node(null, null)

def check(n: Node): Long =
  if n.left == null then 1 else 1 + check(n.left.nn) + check(n.right.nn)

@main def run(args: String*): Unit =
  val minDepth = 4
  val maxDepth = math.max(if args.nonEmpty then args(0).toInt else 10, minDepth + 2)
  val stretch = maxDepth + 1
  println(s"stretch tree of depth $stretch\t check: ${check(make(stretch))}")
  val longLived = make(maxDepth)
  var d = minDepth
  while d <= maxDepth do
    val iterations = 1L << (maxDepth - d + minDepth)
    var total = 0L
    var i = 0L
    while i < iterations do
      total += check(make(d))
      i += 1
    println(s"$iterations\t trees of depth $d\t check: $total")
    d += 2
  println(s"long lived tree of depth $maxDepth\t check: ${check(longLived)}")
