(* SML's basis has no hash map; this is SML/NJ Library's HashTable, shipped with MLton (words.mlb). *)
val path = hd (CommandLine.arguments ())
val text =
  let val f = TextIO.openIn path
      val s = TextIO.inputAll f
  in TextIO.closeIn f; s end

val counts : (string, int ref) HashTable.hash_table =
  HashTable.mkTable (HashString.hashString, op =) (65536, Fail "not found")

fun add w =
  case HashTable.find counts w of
    SOME r => r := !r + 1
  | NONE => HashTable.insert counts (w, ref 1)

val () = List.app add (String.tokens (fn c => c = #" " orelse c = #"\n") text)

fun after ((w1, n1), (w2, n2)) =
  if n1 <> n2 then n1 < n2 else String.compare (w1, w2) = GREATER

val all = map (fn (w, r) => (w, !r)) (HashTable.listItemsi counts)
val sorted = ListMergeSort.sort after all

val () = print (Int.toString (HashTable.numItems counts) ^ "\n")
val () = List.app (fn (w, n) => print (w ^ " " ^ Int.toString n ^ "\n")) (List.take (sorted, 10))
