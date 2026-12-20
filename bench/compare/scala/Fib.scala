def fib(n: Long): Long = if n < 2 then n else fib(n - 1) + fib(n - 2)

@main def run(): Unit =
  println(fib(35))
