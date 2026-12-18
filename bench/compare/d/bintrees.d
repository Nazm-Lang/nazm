import std.conv : to;
import std.stdio;

final class Node {
    Node left, right;
}

Node make(int depth) {
    auto n = new Node;
    if (depth > 0) {
        n.left = make(depth - 1);
        n.right = make(depth - 1);
    }
    return n;
}

long check(const Node n) {
    return n.left !is null ? 1 + check(n.left) + check(n.right) : 1;
}

void main(string[] args) {
    int minDepth = 4;
    int maxDepth = args.length > 1 ? args[1].to!int : 10;
    if (maxDepth < minDepth + 2) maxDepth = minDepth + 2;
    int stretch = maxDepth + 1;
    writefln("stretch tree of depth %d\t check: %d", stretch, check(make(stretch)));
    auto longLived = make(maxDepth);
    for (int d = minDepth; d <= maxDepth; d += 2) {
        long iterations = 1L << (maxDepth - d + minDepth);
        long total = 0;
        foreach (_; 0 .. iterations)
            total += check(make(d));
        writefln("%d\t trees of depth %d\t check: %d", iterations, d, total);
    }
    writefln("long lived tree of depth %d\t check: %d", maxDepth, check(longLived));
}
