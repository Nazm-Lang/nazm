let rec fib (n: int64) : int64 = if n < 2L then n else fib (n - 1L) + fib (n - 2L)

printfn "%d" (fib 35L)
