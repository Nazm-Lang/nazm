// Koka's standard library has no hash map and no sort, so this is the same open-addressing
// table as the C program (mutable local vectors) plus a small merge sort.
import std/os/env
import std/os/file
import std/os/path

val cap = 65536

fun hash(w : string) : int
  var h := 0
  w.foreach fn(c)
    h := (h * 31 + c.int) % 1000003
  h % cap

// The entry that sorts first: higher count, then word ascending.
fun before(a : (string, int), b : (string, int)) : bool
  val (wa, ca) = a
  val (wb, cb) = b
  if ca != cb then ca > cb else wa < wb

fun merge(xs : list<(string, int)>, ys : list<(string, int)>) : div list<(string, int)>
  match xs
    Nil -> ys
    Cons(x, xx) -> match ys
      Nil -> xs
      Cons(y, yy) ->
        if before(y, x) then Cons(y, merge(xs, yy)) else Cons(x, merge(xx, ys))

fun msort(xs : list<(string, int)>, n : int) : div list<(string, int)>
  if n <= 1 then xs else
    val (a, b) = xs.split(n / 2)
    merge(msort(a, n / 2), msort(b, n - n / 2))

fun tally(text : string) : <div,exn> (list<(string, int)>, int)
  var keys := vector(cap, "")
  var cnts := vector(cap, 0)
  var distinct := 0
  fun find(w, i)
    if keys[i] == "" || keys[i] == w then i else find(w, (i + 1) % cap)
  text.split("\n").foreach fn(line)
    line.split(" ").foreach fn(w)
      if w != "" then
        val i = find(w, hash(w))
        if keys[i] == "" then
          keys[i] := w
          distinct := distinct + 1
        cnts[i] := cnts[i] + 1
  var entries := []
  for(cap) fn(i)
    if keys[i] != "" then entries := Cons((keys[i], cnts[i]), entries)
  (entries, distinct)

fun main()
  val text = match get-argv().tail
    Cons(f, _) -> read-text-file(f.path)
    Nil -> ""
  val (entries, distinct) = tally(text)
  println(distinct)
  msort(entries, distinct).take(10).foreach fn((w, c))
    println(w ++ " " ++ c.show)
