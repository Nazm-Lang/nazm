datatype tree = Leaf | Node of tree * tree

(* a depth-0 tree is one Node, as in the C program: 2^(d+1) - 1 nodes in all *)
fun make 0 = Node (Leaf, Leaf)
  | make d = Node (make (d - 1), make (d - 1))

fun check Leaf = 0
  | check (Node (l, r)) = 1 + check l + check r

val minDepth = 4
val maxDepth =
  Int.max (case CommandLine.arguments () of a :: _ => valOf (Int.fromString a) | [] => 10,
           minDepth + 2)
val stretch = maxDepth + 1

val () = print ("stretch tree of depth " ^ Int.toString stretch ^ "\t check: "
                ^ Int.toString (check (make stretch)) ^ "\n")
val longLived = make maxDepth

fun total (d, i, acc) = if i = 0 then acc else total (d, i - 1, acc + check (make d))

fun depths d =
  if d > maxDepth then ()
  else
    let
      val iterations = Word.toInt (Word.<< (0w1, Word.fromInt (maxDepth - d + minDepth)))
    in
      print (Int.toString iterations ^ "\t trees of depth " ^ Int.toString d ^ "\t check: "
             ^ Int.toString (total (d, iterations, 0)) ^ "\n");
      depths (d + 2)
    end

val () = depths minDepth
val () = print ("long lived tree of depth " ^ Int.toString maxDepth ^ "\t check: "
                ^ Int.toString (check longLived) ^ "\n")
