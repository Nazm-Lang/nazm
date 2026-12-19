import gleam/int
import gleam/io

@external(erlang, "bench_ffi", "args")
fn args() -> List(String)

type Tree {
  Leaf
  Node(Tree, Tree)
}

fn make(depth: Int) -> Tree {
  case depth {
    0 -> Leaf
    _ -> Node(make(depth - 1), make(depth - 1))
  }
}

fn check(tree: Tree) -> Int {
  case tree {
    Leaf -> 1
    Node(l, r) -> 1 + check(l) + check(r)
  }
}

fn build(d: Int, left: Int, total: Int) -> Int {
  case left {
    0 -> total
    _ -> build(d, left - 1, total + check(make(d)))
  }
}

fn trees(d: Int, max: Int, min: Int, long_lived: Tree) -> Nil {
  case d > max {
    True ->
      io.println(
        "long lived tree of depth "
        <> int.to_string(max)
        <> "\t check: "
        <> int.to_string(check(long_lived)),
      )
    False -> {
      let iterations = int.bitwise_shift_left(1, max - d + min)
      let total = build(d, iterations, 0)
      io.println(
        int.to_string(iterations)
        <> "\t trees of depth "
        <> int.to_string(d)
        <> "\t check: "
        <> int.to_string(total),
      )
      trees(d + 2, max, min, long_lived)
    }
  }
}

pub fn main() {
  let min_depth = 4
  let max_depth = case args() {
    [s] -> {
      let assert Ok(n) = int.parse(s)
      int.max(n, min_depth + 2)
    }
    _ -> 10
  }
  let stretch = max_depth + 1
  io.println(
    "stretch tree of depth "
    <> int.to_string(stretch)
    <> "\t check: "
    <> int.to_string(check(make(stretch))),
  )
  trees(min_depth, max_depth, min_depth, make(max_depth))
}
