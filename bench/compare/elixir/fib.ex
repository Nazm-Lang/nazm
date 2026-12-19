defmodule Fib do
  def fib(n) when n < 2, do: n
  def fib(n), do: fib(n - 1) + fib(n - 2)
end

defmodule Bench do
  def main(_argv), do: IO.puts(Fib.fib(35))
end
