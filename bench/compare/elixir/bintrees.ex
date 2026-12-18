defmodule BinTrees do
  def make(0), do: :leaf
  def make(depth), do: {make(depth - 1), make(depth - 1)}

  def check(:leaf), do: 1
  def check({l, r}), do: 1 + check(l) + check(r)

  def trees(d, max, _min, long_lived) when d > max do
    IO.puts("long lived tree of depth #{max}\t check: #{check(long_lived)}")
  end

  def trees(d, max, min, long_lived) do
    iterations = Bitwise.bsl(1, max - d + min)
    total = Enum.reduce(1..iterations, 0, fn _, acc -> acc + check(make(d)) end)
    IO.puts("#{iterations}\t trees of depth #{d}\t check: #{total}")
    trees(d + 2, max, min, long_lived)
  end
end

defmodule Bench do
  def main(argv) do
    min_depth = 4

    max_depth =
      case argv do
        [s] -> max(String.to_integer(s), min_depth + 2)
        _ -> 10
      end

    stretch = max_depth + 1
    IO.puts("stretch tree of depth #{stretch}\t check: #{BinTrees.check(BinTrees.make(stretch))}")
    BinTrees.trees(min_depth, max_depth, min_depth, BinTrees.make(max_depth))
  end
end
