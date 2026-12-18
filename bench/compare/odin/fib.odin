package main

import "core:fmt"

fib :: proc(n: int) -> int {
	return n if n < 2 else fib(n - 1) + fib(n - 2)
}

main :: proc() {
	fmt.println(fib(35))
}
