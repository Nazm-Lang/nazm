import std/os/env

type tree
  Leaf
  Node(left : tree, right : tree)

fun make(depth : int)
  if depth > 0 then Node(make(depth - 1), make(depth - 1)) else Node(Leaf, Leaf)

fun check(t : tree)
  match t
    Node(Leaf, _) -> 1
    Node(l, r) -> 1 + check(l) + check(r)
    Leaf -> 0

fun sum-checks(i : int, d : int, acc : int)
  if i <= 0 then acc else sum-checks(i - 1, d, acc + check(make(d)))

fun depths(d : int, max-depth : int, min-depth : int)
  if d <= max-depth then
    val iterations = pow(2, max-depth - d + min-depth)
    val total = sum-checks(iterations, d, 0)
    println(iterations.show ++ "\t trees of depth " ++ d.show ++ "\t check: " ++ total.show)
    depths(d + 2, max-depth, min-depth)

fun main()
  val min-depth = 4
  val arg = match get-argv().tail
    Cons(a, _) -> a.parse-int.default(10)
    Nil -> 10
  val max-depth = max(arg, min-depth + 2)
  val stretch = max-depth + 1
  println("stretch tree of depth " ++ stretch.show ++ "\t check: " ++ check(make(stretch)).show)
  val long-lived = make(max-depth)
  depths(min-depth, max-depth, min-depth)
  println("long lived tree of depth " ++ max-depth.show ++ "\t check: " ++ check(long-lived).show)
