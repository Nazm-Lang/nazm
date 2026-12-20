proc fib(n: int): int {
  return if n < 2 then n else fib(n - 1) + fib(n - 2);
}

writeln(fib(35));
