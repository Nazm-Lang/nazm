long fib (long n) {
	return n < 2 ? n : fib (n - 1) + fib (n - 2);
}

void main () {
	stdout.printf ("%ld\n", fib (35));
}
