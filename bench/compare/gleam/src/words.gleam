import gleam/bit_array
import gleam/dict
import gleam/dynamic.{type Dynamic}
import gleam/int
import gleam/io
import gleam/list
import gleam/option.{None, Some}
import gleam/order
import gleam/string

@external(erlang, "bench_ffi", "args")
fn args() -> List(String)

@external(erlang, "file", "read_file")
fn read_file(path: String) -> Result(BitArray, Dynamic)

fn count(
  counts: dict.Dict(String, Int),
  word: String,
) -> dict.Dict(String, Int) {
  dict.upsert(counts, word, fn(n) {
    case n {
      Some(n) -> n + 1
      None -> 1
    }
  })
}

fn before(a: #(String, Int), b: #(String, Int)) -> order.Order {
  case int.compare(b.1, a.1) {
    order.Eq -> string.compare(a.0, b.0)
    other -> other
  }
}

pub fn main() {
  let assert [path] = args()
  let assert Ok(bytes) = read_file(path)
  let assert Ok(text) = bit_array.to_string(bytes)
  let counts =
    text
    |> string.replace("\n", " ")
    |> string.split(" ")
    |> list.filter(fn(w) { w != "" })
    |> list.fold(dict.new(), count)
  io.println(int.to_string(dict.size(counts)))
  counts
  |> dict.to_list
  |> list.sort(before)
  |> list.take(10)
  |> list.each(fn(entry) {
    io.println(entry.0 <> " " <> int.to_string(entry.1))
  })
}
