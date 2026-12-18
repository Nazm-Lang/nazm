fib <- function(n) if (n < 2) n else fib(n - 1) + fib(n - 2)

cat(format(fib(35), scientific = FALSE), "\n", sep = "")
