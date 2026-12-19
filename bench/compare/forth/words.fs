\ Forth has no fnv map: this is a hand-built open-addressing tbl (FNV-1a, linear probing),
\ the same shape as the C program's. An entry is three cells: word address, length, count.
65536 constant cap
cap 1- constant mask
3 cells constant esize
create tbl cap esize * allot
tbl cap esize * erase

: entry ( i -- e ) esize * tbl + ;
: e.len ( e -- a ) cell+ ;
: e.cnt ( e -- a ) 2 cells + ;
: e.used? ( e -- f ) e.len @ 0<> ;

: fnv ( addr u -- h )
  -3750763034362895579 -rot          \ FNV offset basis 14695981039346656037, as a signed cell
  over + swap do
    i c@ xor 1099511628211 *
  loop ;

variable distinct
0 distinct !

: find-slot { a u -- e }
  a u fnv mask and
  begin                              ( i )
    dup entry                        ( i e )
    dup e.used? if
      dup @ over e.len @ a u str= if nip exit then
      drop 1+ mask and
    else nip exit then
  again ;

: add-word { a u -- }
  a u find-slot { e }
  e e.used? 0= if a e ! u e e.len ! 1 distinct +! then
  1 e e.cnt +! ;

: sep? ( c -- f ) dup 32 = swap 10 = or ;

: scan-words { text len -- }
  text len + { end }
  text { p }
  0 { s }
  begin p end u< while
    p c@ sep? if p 1+ to p else
      p to s
      begin p end u< if p c@ sep? 0= else false then while p 1+ to p repeat
      s p s - add-word
    then
  repeat ;

\ is e ahead of b: more occurrences, or as many and the word sorts first
: ahead? { e b -- f }
  e e.cnt @ b e.cnt @ 2dup <> if >
  else 2drop e dup @ swap e.len @ b dup @ swap e.len @ compare 0< then ;

: best-entry ( -- e|0 )
  0 cap 0 do
    i entry dup e.cnt @ 0> if
      over 0= if nip else 2dup swap ahead? if nip else drop then then
    else drop then
  loop ;

: show ( e -- )
  dup @ over e.len @ type space
  dup e.cnt @ 0 .r cr
  0 swap e.cnt ! ;

: main
  next-arg slurp-file scan-words
  distinct @ 0 .r cr
  10 0 do best-entry show loop ;

main
bye
