class Node(val left: Node?, val right: Node?)

fun make(depth: Int): Node =
    if (depth > 0) Node(make(depth - 1), make(depth - 1)) else Node(null, null)

fun check(n: Node): Long =
    if (n.left == null) 1 else 1 + check(n.left) + check(n.right!!)

fun main(args: Array<String>) {
    val minDepth = 4
    val maxDepth = maxOf(if (args.isNotEmpty()) args[0].toInt() else 10, minDepth + 2)
    val stretch = maxDepth + 1
    println("stretch tree of depth $stretch\t check: ${check(make(stretch))}")
    val longLived = make(maxDepth)
    var d = minDepth
    while (d <= maxDepth) {
        val iterations = 1L shl (maxDepth - d + minDepth)
        var total = 0L
        for (i in 0 until iterations) total += check(make(d))
        println("$iterations\t trees of depth $d\t check: $total")
        d += 2
    }
    println("long lived tree of depth $maxDepth\t check: ${check(longLived)}")
}
