type tree = Leaf | Node of tree * tree

let rec make depth = if depth > 0 then Node (make (depth - 1), make (depth - 1)) else Node (Leaf, Leaf)

let rec check = function Leaf -> 0 | Node (Leaf, Leaf) -> 1 | Node (l, r) -> 1 + check l + check r

let () =
  let min_depth = 4 in
  let max_depth = max (if Array.length Sys.argv > 1 then int_of_string Sys.argv.(1) else 10) (min_depth + 2) in
  let stretch = max_depth + 1 in
  Printf.printf "stretch tree of depth %d\t check: %d\n" stretch (check (make stretch));
  let long_lived = make max_depth in
  let d = ref min_depth in
  while !d <= max_depth do
    let iterations = 1 lsl (max_depth - !d + min_depth) in
    let total = ref 0 in
    for _ = 1 to iterations do total := !total + check (make !d) done;
    Printf.printf "%d\t trees of depth %d\t check: %d\n" iterations !d !total;
    d := !d + 2
  done;
  Printf.printf "long lived tree of depth %d\t check: %d\n" max_depth (check long_lived)
