package main

import "core:fmt"
import "core:os"
import "core:strconv"

Node :: struct {
	left, right: ^Node,
}

make_tree :: proc(depth: int) -> ^Node {
	n := new(Node)
	if depth > 0 {
		n.left = make_tree(depth - 1)
		n.right = make_tree(depth - 1)
	}
	return n
}

check :: proc(n: ^Node) -> int {
	return 1 + check(n.left) + check(n.right) if n.left != nil else 1
}

release :: proc(n: ^Node) {
	if n.left != nil {
		release(n.left)
		release(n.right)
	}
	free(n)
}

main :: proc() {
	min_depth := 4
	max_depth := 10
	if len(os.args) > 1 {
		max_depth, _ = strconv.parse_int(os.args[1])
	}
	if max_depth < min_depth + 2 {
		max_depth = min_depth + 2
	}
	stretch := max_depth + 1
	s := make_tree(stretch)
	fmt.printf("stretch tree of depth %d\t check: %d\n", stretch, check(s))
	release(s)
	long_lived := make_tree(max_depth)
	for d := min_depth; d <= max_depth; d += 2 {
		iterations := 1 << uint(max_depth - d + min_depth)
		total := 0
		for _ in 0 ..< iterations {
			t := make_tree(d)
			total += check(t)
			release(t)
		}
		fmt.printf("%d\t trees of depth %d\t check: %d\n", iterations, d, total)
	}
	fmt.printf("long lived tree of depth %d\t check: %d\n", max_depth, check(long_lived))
	release(long_lived)
}
