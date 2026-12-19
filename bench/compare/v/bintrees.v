import os

struct Node {
	left  &Node = unsafe { nil }
	right &Node = unsafe { nil }
}

fn make(depth int) &Node {
	if depth > 0 {
		return &Node{
			left: make(depth - 1)
			right: make(depth - 1)
		}
	}
	return &Node{}
}

fn check(n &Node) i64 {
	if !isnil(n.left) {
		return 1 + check(n.left) + check(n.right)
	}
	return 1
}

fn main() {
	min_depth := 4
	mut max_depth := if os.args.len > 1 { os.args[1].int() } else { 10 }
	if max_depth < min_depth + 2 {
		max_depth = min_depth + 2
	}
	stretch := max_depth + 1
	println('stretch tree of depth ${stretch}\t check: ${check(make(stretch))}')
	long_lived := make(max_depth)
	for d := min_depth; d <= max_depth; d += 2 {
		iterations := i64(1) << (max_depth - d + min_depth)
		mut total := i64(0)
		for _ in 0 .. iterations {
			total += check(make(d))
		}
		println('${iterations}\t trees of depth ${d}\t check: ${total}')
	}
	println('long lived tree of depth ${max_depth}\t check: ${check(long_lived)}')
}
