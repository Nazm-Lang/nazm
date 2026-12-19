\ A node is two cells, left and right, from ALLOCATE and returned by FREE, as in the C program.
: make ( depth -- node )
  2 cells allocate throw >r
  dup 0> if
    1- dup recurse r@ ! recurse r@ cell+ !
  else drop 0 r@ ! 0 r@ cell+ ! then
  r> ;

: check ( node -- n )
  dup @ 0= if drop 1 exit then
  dup @ recurse swap cell+ @ recurse + 1+ ;

: release ( node -- )
  dup @ if dup @ recurse dup cell+ @ recurse then
  free throw ;

: .tab 9 emit ;

4 constant min-depth
variable max-depth

: arg-depth ( -- n ) next-arg dup 0= if 2drop 10 else 0 0 2swap >number 2drop drop then ;

\ build, check and free `iterations` trees of depth d; the sum of their checks
: trees ( iterations d -- total )
  0 -rot swap 0 do dup make dup check swap release rot + swap loop drop ;

: depths
  max-depth @ 1+ min-depth do
    1 max-depth @ i - min-depth + lshift
    dup i trees
    swap 0 .r .tab ."  trees of depth " i 0 .r .tab ."  check: " 0 .r cr
  2 +loop ;

: run
  arg-depth min-depth 2 + max max-depth !
  max-depth @ 1+ { stretch }
  ." stretch tree of depth " stretch 0 .r .tab ."  check: "
  stretch make dup check 0 .r cr release
  max-depth @ make { long-lived }
  depths
  ." long lived tree of depth " max-depth @ 0 .r .tab ."  check: "
  long-lived check 0 .r cr
  long-lived release ;

run
bye
