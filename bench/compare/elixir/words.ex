defmodule Bench do
  def main([path]) do
    counts =
      path
      |> File.read!()
      |> String.split([" ", "\n"], trim: true)
      |> Enum.frequencies()

    IO.puts(map_size(counts))

    counts
    |> Enum.sort_by(fn {word, n} -> {-n, word} end)
    |> Enum.take(10)
    |> Enum.each(fn {word, n} -> IO.puts("#{word} #{n}") end)
  end
end
