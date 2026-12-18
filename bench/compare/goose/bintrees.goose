// Binary trees. Goose has no allocator: a tree is a local grow-only array (a pool) of
// 8-byte nodes linked by 4-byte relative references, and discarding the tree is the
// pool going out of scope (one pointer reset). This is Goose's idiom; it is an arena.

import std;
import os;

struct TNode { l: TNode&<u32>?, r: TNode&<u32>? }

recursive fn make(pool: TNode[>..]&, depth: i64) -> TNode& {
    if depth == 0 { return pool.push(TNode {}); }
    let l: TNode& = make(pool, depth - 1);
    let r: TNode& = make(pool, depth - 1);
    return pool.push(TNode { l: l, r: r });
}

recursive fn check(n: TNode&) -> i64 {
    let l = n.l;
    guard l else { return 1; }
    let r = n.r;
    guard r else { return 1; }
    return 1 + check(l) + check(r);
}

fn tree_check(depth: i64) -> i64 {
    var pool: TNode[>..] = [];
    let root: TNode& = make(pool, depth);
    return check(root);
}

fn main() {
    var max_depth = 10;
    if arg_count() > 1 {
        var a: u8[>..] = [];
        arg(1, a);
        let v, ok = parse_int(a);
        if ok { max_depth = v; }
    }
    let min_depth = 4;
    if max_depth < min_depth + 2 { max_depth = min_depth + 2; }
    let stretch = max_depth + 1;
    print("stretch tree of depth ", stretch, "\t check: ", tree_check(stretch));
    var long: TNode[>..] = [];
    let lroot: TNode& = make(long, max_depth);
    var d = min_depth;
    while d <= max_depth {
        let iters = 1 << (max_depth - d + min_depth);
        var sum = 0;
        for i in iters { sum += tree_check(d); }
        print(iters, "\t trees of depth ", d, "\t check: ", sum);
        d += 2;
    }
    print("long lived tree of depth ", max_depth, "\t check: ", check(lroot));
}
