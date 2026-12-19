fn fib(n i64) i64 {
	return if n < 2 { n } else { fib(n - 1) + fib(n - 2) }
}

fn main() {
	println(fib(35))
}
