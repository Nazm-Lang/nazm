# Language study, quiet window 2 (2026-12-18/19): 3 rounds aggregated

median = median of the 3 round medians; min = best single run; spread = max/min of round medians - 1 (>10% flagged ~).
Rank = language rank by its fastest variant.

## hello (57 languages)

| rank | language | variant | median ms | min ms | spread | RSS KiB | binary KiB | build ms | safety |
|---:|---|---|---:|---:|---:|---:|---:|---:|---|
| 1 | C | clang -O2 | 1.6 | 1.6 | 2% | 1456 | 33 | 61 | none |
| 2 | Assembly | clang (hand-written aarch64 assembly) | 1.6 | 1.5 | 2% | 1424 | 33 | 59 | none |
| 3 | V | v -prod | 1.6 | 1.6 | 3% | 1456 | 33 | 128 | bounds checks on; integer overflow wraps; Boehm GC by default |
| 4 | Nazm | nazm build --opt-level 2 (user cache warm) | 1.6 | 1.6 | 7% | 1456 | 34 | 447 | as above |
| 5 | C++ | clang++ -O2 | 1.6 | 1.6 | 1% | 1456 | 35 | 499 | none |
| 6 | Swift | swiftc -O | 1.7 | 1.6 | 2% | 1680 | 49 | 234 | overflow, bounds, memory |
| 7 | Odin | odin -o:speed | 1.7 | 1.7 | 1% | 1600 | 243 | 2045 | bounds checks on; integer overflow wraps; manual memory (no GC) |
| 8 | Nim | nim c -d:release | 1.7 | 1.7 | 9% | 1520 | 73 | 446 | overflow, bounds, memory (ORC); checks stay on in release |
|  | Nazm | nazm build --opt-level 2 | 1.8~ | 1.6 | 32% | 1440 | 34 | 386 | overflow, bounds, memory; races refused at compile time |
| 9 | Pascal | fpc -O3 | 1.8 | 1.8 | 3% | 1680 | 426 | 86 | none (range and overflow checks off by default) |
| 10 | Rust | rustc -C opt-level=3 | 1.9 | 1.9 | 2% | 1632 | 432 | 105 | bounds, memory, races (compile time); overflow wraps |
|  | Rust | rustc -C opt-level=3 -C overflow-checks=on | 2.0 | 1.9 | 2% | 1632 | 432 | 105 | overflow, bounds, memory, races (compile time) |
| 11 | Goose | goose build | 2.1 | 2.0 | 4% | 1552 | 92 | 106 | bounds (BCE removes provable ones), memory (scoped data stacks, no free); signed overflow wraps (checked only with --debug) |
| 12 | C3 | c3c -O3 --safe=yes | 2.1 | 2.0 | 1% | 1520 | 175 | 1160 | bounds, null, contracts (run time); integer overflow wraps; manual memory |
| 13 | Standard ML | mlton | 2.2~ | 2.1 | 19% | 1600 | 126 | 1836 | overflow (raises Overflow), bounds, memory; static types |
| 14 | Zig | zig build-exe -O ReleaseFast | 2.2 | 2.1 | 2% | 1584 | 387 | 7228 | none |
|  | Zig | zig build-exe -O ReleaseSafe | 2.2 | 2.2 | 1% | 1744 | 516 | 8348 | overflow, bounds |
| 15 | Koka | koka -O2 | 2.3 | 2.1 | 2% | 2528 | 1051 | 613 | bounds, memory (Perceus reference counting); integers do not overflow (bigint) |
| 16 | OCaml | ocamlopt | 2.3 | 2.2 | 2% | 1904 | 376 | 134 | bounds, memory; integers 63-bit and wrap |
| 17 | Ada | gnatmake -O2 | 2.4 | 2.4 | 2% | 1616 | 424 | 923 | overflow, bounds (GNAT's default checks) |
| 18 | LuaJIT | luajit | 2.4 | 2.4 | 3% | 1712 |  |  | bounds, memory; numbers are doubles |
| 19 | Go | go build | 2.6 | 2.5 | 2% | 4064 | 2373 | 58 | bounds, memory; overflow wraps; races only under -race |
| 20 | Lua | lua | 2.6 | 2.6 | 1% | 1744 |  |  | bounds, memory; numbers are doubles or 64-bit integers (wrap) |
| 21 | Objective-C | clang -O2 -fobjc-arc | 3.0 | 3.0 | 1% | 4736 | 49 | 293 | none (ARC reclaims memory; no overflow or bounds checks) |
| 22 | Fortran | gfortran -O2 | 3.3 | 3.2 | 1% | 1776 | 33 | 112 | none |
|  | Fortran | gfortran -O2 -fcheck=all -ftrapv | 3.4 | 3.3 | 2% | 1792 | 33 | 114 | overflow, bounds (run time) |
| 23 | Scheme (CHICKEN) | csc -O3 | 3.9 | 3.8 | 5% | 4816 | 50 | 233 | bounds, type, memory; integers overflow into flonums |
| 24 | Crystal | crystal --release | 4.1 | 4.0 | 1% | 3024 | 422 | 599 | bounds, integer overflow raises, nil-checked types; GC memory |
| 25 | Perl | perl | 4.2 | 4.2 | 3% | 3360 |  |  | bounds, memory; integers promote to doubles |
| 26 | D | ldc2 -O3 | 4.3 | 4.2 | 1% | 2240 | 1156 | 179 | bounds checks on (no -release); integer overflow wraps; GC memory |
| 27 | Haxe | haxe --cpp (hxcpp) | 4.6 | 4.5 | 10% | 6816 | 824 | 331 | bounds (checked), memory (GC), null-checked at run time; Int wraps; native C++ via hxcpp |
| 28 | Vala | valac -X -O2 | 5.6 | 5.5 | 1% | 5440 | 33 | 127 | none beyond GLib asserts (no bounds checks); reference-counted memory; C integers wrap |
| 29 | Forth | gforth-fast | 5.7 | 5.7 | 1% | 2400 |  |  | none (no bounds or type checks; raw memory access) |
| 30 | COBOL | cobc -x -O2 | 6.9 | 6.9 | 0% | 2720 | 33 | 122 | none (size errors only where ON SIZE ERROR is written) |
| 31 | TypeScript | bun | 10.9 | 10.7 | 2% | 20832 |  |  | bounds, memory; numbers are doubles |
| 32 | JavaScript | bun | 11.0 | 10.8 | 1% | 20800 |  |  | bounds, memory; numbers are doubles |
| 33 | Tcl | tclsh | 13.0 | 12.9 | 1% | 9232 |  |  | bounds (errors), memory; integers do not overflow (bignums); everything is a string |
|  | C | clang -O2 -fsanitize=address,undefined | 13.7 | 13.6 | 1% | 26640 | 49 | 62 | overflow, bounds, memory (sanitizers, run time) |
| 34 | Dart | dart compile exe | 13.8 | 13.4 | 2% | 12016 | 5582 | 757 | bounds, memory, null safety; overflow wraps (64-bit ints) |
|  | C++ | clang++ -O2 -fsanitize=address,undefined | 13.9 | 13.7 | 3% | 26688 | 55 | 548 | overflow, bounds, memory (sanitizers, run time) |
| 35 | Common Lisp | sbcl (save-lisp-and-die) | 14.6 | 14.4 | 1% | 41456 | 36870 | 203 | overflow (integers are bignums), bounds, memory; type checks at default safety |
|  | TypeScript | deno | 15.5 | 15.2 | 1% | 33424 |  |  | bounds, memory; numbers are doubles |
| 36 | Python | python3 | 20.4 | 19.3 | 5% | 12624 |  |  | bounds, memory; integers do not overflow |
| 37 | Haskell | ghc -O2 | 20.7~ | 18.2 | 13% | 11376 | 13073 | 121 | bounds (except unsafeRead/unsafeWrite in nbody), memory; Int wraps at 64 bits |
| 38 | Guile | guile | 21.1 | 20.9 | 1% | 11344 |  |  | bounds, memory; integers do not overflow |
|  | Nazm | nazm run (interpreter) | 22.3 | 22.2 | 1% | 13152 |  |  | as above |
|  | Python | pypy3 | 25.1 | 24.8 | 2% | 29728 |  |  | bounds, memory; integers do not overflow (bignums) |
| 39 | Prolog | swipl -O (saved state) | 25.9 | 25.7 | 1% | 12784 | 245 | 146 | bounds, memory; integers do not overflow (bignums); dynamic types |
| 40 | Java | javac + java | 28.7 | 28.3 | 2% | 38048 |  | 282 | bounds, memory; overflow wraps |
|  | JavaScript | node | 29.7 | 29.5 | 1% | 43680 |  |  | bounds, memory; numbers are doubles |
| 41 | C# | dotnet build -c Release | 30.3 | 29.9 | 6% | 41104 | 70 | 238 | bounds, memory; overflow wraps |
| 42 | F# | dotnet build -c Release (F#) | 38.3 | 38.1 | 6% | 41136 |  | 235 | bounds, memory; overflow wraps |
| 43 | Ruby | ruby | 40.6 | 40.3 | 1% | 17632 |  |  | bounds, memory; integers do not overflow |
| 44 | Kotlin | kotlinc + java | 41.0 | 40.5 | 1% | 41088 |  | 2656 | bounds, memory, null checks; overflow wraps |
| 45 | Chapel | chpl --fast | 43.6 | 43.2 | 1% | 19920 | 854 | 4359 | none (--fast turns off bounds, nil and overflow checks) |
| 46 | Idris 2 | idris2 (Chez) | 56.0 | 55.4 | 1% | 50784 | 0 | 442 | bounds, memory; Int wraps at 64 bits; Integer does not overflow |
| 47 | PHP | php | 67.2 | 66.4 | 6% | 24608 |  |  | bounds (warning, null), memory; integers promote to floats on overflow |
| 48 | Racket | raco exe | 75.4 | 74.8 | 4% | 81536 | 54985 | 852 | bounds, memory; integers do not overflow (bignums); flonum ops unchecked-free |
| 49 | Pony | ponyc (release) | 91.3~ | 79.0 | 13% | 4176 | 267 | 1353 | bounds (partial array access), memory (GC), data races refused at compile time by reference capabilities; integer overflow wraps |
| 50 | Scala | scala-cli + java | 99.7 | 98.4 | 0% | 51056 |  | 3061 | bounds, memory; overflow wraps |
| 51 | Julia | julia | 115.9 | 115.4 | 0% | 185712 |  |  | bounds, memory; integers wrap at 64 bits |
| 52 | Erlang | erlc + erl | 124.0 | 119.4 | 6% | 73200 |  | 195 | bounds, memory; integers do not overflow (bignums); no shared mutable state |
| 53 | Gleam | gleam export erlang-shipment | 127.0 | 124.7 | 1% | 74384 |  | 401 | types checked at compile time, memory; integers do not overflow on the BEAM; no shared mutable state |
| 54 | R | Rscript | 148.3 | 147.9 | 1% | 66624 |  |  | bounds, memory; numbers are doubles (no integer wrap) |
| 55 | Elixir | elixirc + elixir | 207.8 | 205.0 | 2% | 79936 |  | 333 | bounds, memory; integers do not overflow (bignums); no shared mutable state |
| 56 | Groovy | groovyc + java (@CompileStatic) | 237.2 | 234.7 | 3% | 80032 |  | 657 | bounds, memory, null checks; overflow wraps |
| 57 | Clojure | clojure | 332.9 | 328.5 | 0% | 95248 |  |  | bounds, memory; arithmetic on longs throws on overflow |

## fib (57 languages)

| rank | language | variant | median ms | min ms | spread | RSS KiB | binary KiB | build ms | safety |
|---:|---|---|---:|---:|---:|---:|---:|---:|---|
| 1 | Fortran | gfortran -O2 | 3.4 | 3.3 | 1% | 1776 | 33 | 138 | none |
|  | Fortran | gfortran -O2 -fcheck=all -ftrapv | 3.6 | 3.5 | 1% | 1808 | 34 | 149 | overflow, bounds (run time) |
| 2 | Ada | gnatmake -O2 | 13.0 | 12.9 | 0% | 1648 | 473 | 965 | overflow, bounds (GNAT's default checks) |
| 3 | Goose | goose build | 29.2 | 29.1 | 1% | 1536 | 92 | 107 | bounds (BCE removes provable ones), memory (scoped data stacks, no free); signed overflow wraps (checked only with --debug) |
| 4 | C | clang -O2 | 34.9 | 34.9 | 0% | 1456 | 33 | 63 | none |
| 5 | C++ | clang++ -O2 | 35.0 | 34.9 | 0% | 1472 | 35 | 501 | none |
| 6 | Odin | odin -o:speed | 35.2 | 35.1 | 1% | 1584 | 243 | 2044 | bounds checks on; integer overflow wraps; manual memory (no GC) |
| 7 | Rust | rustc -C opt-level=3 | 35.3 | 35.2 | 0% | 1648 | 433 | 110 | bounds, memory, races (compile time); overflow wraps |
| 8 | C3 | c3c -O3 --safe=yes | 35.4 | 35.3 | 2% | 1568 | 175 | 1163 | bounds, null, contracts (run time); integer overflow wraps; manual memory |
| 9 | Zig | zig build-exe -O ReleaseFast | 35.5 | 35.4 | 0% | 1648 | 387 | 7249 | none |
| 10 | Objective-C | clang -O2 -fobjc-arc | 36.4 | 36.3 | 1% | 4736 | 33 | 295 | none (ARC reclaims memory; no overflow or bounds checks) |
| 11 | V | v -prod | 36.7 | 36.6 | 1% | 2528 | 166 | 154 | bounds checks on; integer overflow wraps; Boehm GC by default |
| 12 | D | ldc2 -O3 | 36.7 | 36.7 | 0% | 2240 | 1157 | 189 | bounds checks on (no -release); integer overflow wraps; GC memory |
| 13 | Haxe | haxe --cpp (hxcpp) | 38.0 | 37.8 | 1% | 6800 | 824 | 327 | bounds (checked), memory (GC), null-checked at run time; Int wraps; native C++ via hxcpp |
| 14 | Vala | valac -X -O2 | 39.0 | 38.9 | 2% | 5424 | 33 | 157 | none beyond GLib asserts (no bounds checks); reference-counted memory; C integers wrap |
| 15 | Go | go build | 39.3 | 39.1 | 1% | 4128 | 2373 | 58 | bounds, memory; overflow wraps; races only under -race |
| 16 | Assembly | clang (hand-written aarch64 assembly) | 43.8 | 43.6 | 1% | 1440 | 33 | 60 | none |
| 17 | Nazm | nazm build --opt-level 2 (user cache warm) | 43.8 | 43.7 | 1% | 1472 | 34 | 462 | as above |
|  | Nazm | nazm build --opt-level 2 | 43.9 | 43.8 | 1% | 1472 | 34 | 422 | overflow, bounds, memory; races refused at compile time |
|  | Rust | rustc -C opt-level=3 -C overflow-checks=on | 44.1 | 44.0 | 0% | 1648 | 433 | 109 | overflow, bounds, memory, races (compile time) |
| 18 | OCaml | ocamlopt | 44.3 | 44.2 | 0% | 2304 | 1011 | 197 | bounds, memory; integers 63-bit and wrap |
|  | Zig | zig build-exe -O ReleaseSafe | 44.3 | 44.2 | 0% | 1792 | 516 | 8323 | overflow, bounds |
| 19 | Koka | koka -O2 | 44.4 | 44.3 | 1% | 2512 | 1051 | 622 | bounds, memory (Perceus reference counting); integers do not overflow (bigint) |
| 20 | Swift | swiftc -O | 44.4 | 44.3 | 3% | 1792 | 49 | 246 | overflow, bounds, memory |
| 21 | Crystal | crystal --release | 46.3 | 46.2 | 0% | 2992 | 422 | 599 | bounds, integer overflow raises, nil-checked types; GC memory |
|  | C | clang -O2 -fsanitize=address,undefined | 56.0 | 55.8 | 0% | 26640 | 49 | 63 | overflow, bounds, memory (sanitizers, run time) |
|  | C++ | clang++ -O2 -fsanitize=address,undefined | 56.0 | 55.8 | 0% | 26736 | 55 | 550 | overflow, bounds, memory (sanitizers, run time) |
| 22 | Java | javac + java | 59.1 | 58.7 | 1% | 38192 |  | 288 | bounds, memory; overflow wraps |
| 23 | Nim | nim c -d:release | 66.3 | 66.2 | 1% | 1552 | 74 | 447 | overflow, bounds, memory (ORC); checks stay on in release |
| 24 | JavaScript | bun | 66.8 | 66.3 | 1% | 26672 |  |  | bounds, memory; numbers are doubles |
| 25 | TypeScript | bun | 66.8 | 66.3 | 1% | 26736 |  |  | bounds, memory; numbers are doubles |
| 26 | Haskell | ghc -O2 | 68.2~ | 65.7 | 16% | 11392 | 13073 | 136 | bounds (except unsafeRead/unsafeWrite in nbody), memory; Int wraps at 64 bits |
| 27 | LuaJIT | luajit | 71.3 | 70.2 | 0% | 2000 |  |  | bounds, memory; numbers are doubles |
| 28 | Kotlin | kotlinc + java | 71.4 | 70.7 | 1% | 41056 |  | 2720 | bounds, memory, null checks; overflow wraps |
| 29 | Pascal | fpc -O3 | 74.1 | 73.9 | 2% | 1696 | 426 | 87 | none (range and overflow checks off by default) |
| 30 | Chapel | chpl --fast | 77.2 | 76.0 | 0% | 19904 | 854 | 4372 | none (--fast turns off bounds, nil and overflow checks) |
| 31 | C# | dotnet build -c Release | 77.8 | 77.2 | 1% | 41136 | 70 | 233 | bounds, memory; overflow wraps |
| 32 | F# | dotnet build -c Release (F#) | 87.1 | 86.4 | 1% | 41120 |  | 232 | bounds, memory; overflow wraps |
| 33 | Dart | dart compile exe | 96.1 | 95.2 | 1% | 12032 | 5582 | 757 | bounds, memory, null safety; overflow wraps (64-bit ints) |
| 34 | Common Lisp | sbcl (save-lisp-and-die) | 109.0 | 108.8 | 0% | 41520 | 36934 | 203 | overflow (integers are bignums), bounds, memory; type checks at default safety |
| 35 | Standard ML | mlton | 111.1~ | 111.0 | 48% | 1616 | 126 | 1822 | overflow (raises Overflow), bounds, memory; static types |
| 36 | Python | pypy3 | 111.3 | 111.1 | 1% | 34672 |  |  | bounds, memory; integers do not overflow (bignums) |
|  | TypeScript | deno | 121.7 | 121.2 | 1% | 39664 |  |  | bounds, memory; numbers are doubles |
| 37 | Scala | scala-cli + java | 130.8 | 129.2 | 1% | 51200 |  | 3080 | bounds, memory; overflow wraps |
| 38 | Racket | raco exe | 134.5 | 133.7 | 1% | 81552 | 54985 | 850 | bounds, memory; integers do not overflow (bignums); flonum ops unchecked-free |
|  | JavaScript | node | 135.0 | 134.7 | 1% | 47936 |  |  | bounds, memory; numbers are doubles |
| 39 | Julia | julia | 168.7 | 168.1 | 1% | 203024 |  |  | bounds, memory; integers wrap at 64 bits |
| 40 | Pony | ponyc (release) | 181.1 | 161.8 | 8% | 4224 | 290 | 1400 | bounds (partial array access), memory (GC), data races refused at compile time by reference capabilities; integer overflow wraps |
| 41 | Forth | gforth-fast | 197.7 | 197.4 | 0% | 2400 |  |  | none (no bounds or type checks; raw memory access) |
| 42 | Gleam | gleam export erlang-shipment | 211.5 | 209.4 | 1% | 73344 |  | 402 | types checked at compile time, memory; integers do not overflow on the BEAM; no shared mutable state |
| 43 | Erlang | erlc + erl | 214.5 | 204.3 | 3% | 73200 |  | 197 | bounds, memory; integers do not overflow (bignums); no shared mutable state |
| 44 | Guile | guile | 221.0 | 220.5 | 0% | 11376 |  |  | bounds, memory; integers do not overflow |
| 45 | Groovy | groovyc + java (@CompileStatic) | 239.9~ | 237.5 | 212% | 74368 |  | 875 | bounds, memory, null checks; overflow wraps |
| 46 | Elixir | elixirc + elixir | 292.6 | 291.2 | 0% | 80704 |  | 337 | bounds, memory; integers do not overflow (bignums); no shared mutable state |
| 47 | Clojure | clojure | 504.0 | 500.7 | 1% | 108912 |  |  | bounds, memory; arithmetic on longs throws on overflow |
| 48 | PHP | php | 594.6 | 592.6 | 0% | 24736 |  |  | bounds (warning, null), memory; integers promote to floats on overflow |
| 49 | Lua | lua | 615.3 | 613.8 | 1% | 1760 |  |  | bounds, memory; numbers are doubles or 64-bit integers (wrap) |
| 50 | Idris 2 | idris2 (Chez) | 628.2 | 626.9 | 0% | 50784 | 0 | 444 | bounds, memory; Int wraps at 64 bits; Integer does not overflow |
| 51 | Scheme (CHICKEN) | csc -O3 | 695.6 | 693.4 | 0% | 13616 | 51 | 242 | bounds, type, memory; integers overflow into flonums |
|  | Python | python3 | 965.6 | 959.6 | 1% | 12656 |  |  | bounds, memory; integers do not overflow |
| 52 | Ruby | ruby | 978.0 | 973.1 | 0% | 17680 |  |  | bounds, memory; integers do not overflow |
| 53 | Prolog | swipl -O (saved state) | 1237.7 | 1220.0 | 1% | 12992 | 245 | 146 | bounds, memory; integers do not overflow (bignums); dynamic types |
| 54 | Perl | perl | 4030.0 | 4013.9 | 0% | 4512 |  |  | bounds, memory; integers promote to doubles |
| 55 | Tcl | tclsh | 5060.0 | 5056.5 | 0% | 9264 |  |  | bounds (errors), memory; integers do not overflow (bignums); everything is a string |
| 56 | R | Rscript | 5847.3 | 5842.4 | 0% | 82608 |  |  | bounds, memory; numbers are doubles (no integer wrap) |
| 57 | COBOL | cobc -x -O2 | 7715.4 | 7689.4 | 0% | 2928 | 51 | 135 | none (size errors only where ON SIZE ERROR is written) |
|  | Nazm | nazm run (interpreter) | 29630.4 | 29575.8 | 0% | 13616 |  |  | as above |

## words (54 languages)

| rank | language | variant | median ms | min ms | spread | RSS KiB | binary KiB | build ms | safety |
|---:|---|---|---:|---:|---:|---:|---:|---:|---|
| 1 | Zig | zig build-exe -O ReleaseFast | 46.9 | 46.7 | 0% | 14976 | 404 | 8098 | none |
| 2 | Goose | goose build | 47.5 | 47.4 | 0% | 14784 | 108 | 324 | bounds (BCE removes provable ones), memory (scoped data stacks, no free); signed overflow wraps (checked only with --debug) |
|  | Zig | zig build-exe -O ReleaseSafe | 53.4 | 53.1 | 0% | 14976 | 534 | 9073 | overflow, bounds |
| 3 | Rust | rustc -C opt-level=3 | 65.1 | 64.8 | 0% | 14928 | 455 | 230 | bounds, memory, races (compile time); overflow wraps |
|  | Rust | rustc -C opt-level=3 -C overflow-checks=on | 66.0 | 65.3 | 1% | 14928 | 456 | 230 | overflow, bounds, memory, races (compile time) |
| 4 | C | clang -O2 | 73.1 | 72.9 | 0% | 15360 | 33 | 73 | none |
| 5 | Odin | odin -o:speed | 78.2 | 76.9 | 2% | 15152 | 332 | 3180 | bounds checks on; integer overflow wraps; manual memory (no GC) |
| 6 | Fortran | gfortran -O2 | 84.5 | 84.4 | 0% | 15952 | 34 | 150 | none |
| 7 | C3 | c3c -O3 --safe=yes | 86.9 | 85.7 | 1% | 15184 | 195 | 1240 | bounds, null, contracts (run time); integer overflow wraps; manual memory |
| 8 | Go | go build | 87.1 | 86.5 | 1% | 62512 | 2408 | 58 | bounds, memory; overflow wraps; races only under -race |
| 9 | Standard ML | mlton | 107.8 | 107.5 | 0% | 189296 | 145 | 2616 | overflow (raises Overflow), bounds, memory; static types |
| 10 | Nazm | nazm build --opt-level 2 (user cache warm) | 110.2~ | 109.5 | 74% | 21456 | 102 | 1949 | as above |
|  | C | clang -O2 -fsanitize=address,undefined | 110.5 | 110.2 | 0% | 42656 | 51 | 85 | overflow, bounds, memory (sanitizers, run time) |
|  | Nazm | nazm build --opt-level 2 | 110.6~ | 109.4 | 11% | 21456 | 102 | 2167 | overflow, bounds, memory; races refused at compile time |
| 11 | Nim | nim c -d:release | 115.4 | 115.1 | 0% | 14848 | 95 | 870 | overflow, bounds, memory (ORC); checks stay on in release |
| 12 | Crystal | crystal --release | 130.3 | 129.5 | 1% | 21280 | 441 | 618 | bounds, integer overflow raises, nil-checked types; GC memory |
| 13 | V | v -prod | 140.4 | 139.5 | 0% | 124368 | 191 | 229 | bounds checks on; integer overflow wraps; Boehm GC by default |
|  | Fortran | gfortran -O2 -fcheck=all -ftrapv | 148.2 | 148.1 | 0% | 15968 | 36 | 179 | overflow, bounds (run time) |
| 14 | C++ | clang++ -O2 | 158.4 | 156.9 | 1% | 2064 | 57 | 773 | none |
| 15 | D | ldc2 -O3 | 166.6 | 166.2 | 0% | 91664 | 1221 | 1085 | bounds checks on (no -release); integer overflow wraps; GC memory |
| 16 | Python | python3 | 222.7 | 221.2 | 0% | 156192 |  |  | bounds, memory; integers do not overflow |
| 17 | LuaJIT | luajit | 229.3 | 222.9 | 3% | 35568 |  |  | bounds, memory; numbers are doubles |
| 18 | PHP | php | 247.2 | 246.8 | 0% | 147424 |  |  | bounds (warning, null), memory; integers promote to floats on overflow |
| 19 | Ada | gnatmake -O2 | 249.1 | 245.7 | 1% | 2752 | 696 | 2964 | overflow, bounds (GNAT's default checks) |
| 20 | Vala | valac -X -O2 | 266.4 | 265.5 | 0% | 34016 | 37 | 200 | none beyond GLib asserts (no bounds checks); reference-counted memory; C integers wrap |
| 21 | Lua | lua | 273.6 | 271.0 | 1% | 17440 |  |  | bounds, memory; numbers are doubles or 64-bit integers (wrap) |
| 22 | Perl | perl | 282.4 | 280.7 | 0% | 170288 |  |  | bounds, memory; integers promote to doubles |
| 23 | JavaScript | bun | 282.4 | 278.2 | 1% | 241920 |  |  | bounds, memory; numbers are doubles |
| 24 | TypeScript | bun | 286.5 | 284.1 | 1% | 243008 |  |  | bounds, memory; numbers are doubles |
| 25 | C# | dotnet build -c Release | 304.7 | 303.1 | 1% | 191024 | 70 | 320 | bounds, memory; overflow wraps |
| 26 | Common Lisp | sbcl (save-lisp-and-die) | 305.5 | 304.6 | 0% | 147632 | 36806 | 208 | overflow (integers are bignums), bounds, memory; type checks at default safety |
|  | Python | pypy3 | 309.0 | 308.5 | 0% | 253696 |  |  | bounds, memory; integers do not overflow (bignums) |
| 27 | F# | dotnet build -c Release (F#) | 329.1 | 327.3 | 2% | 192592 |  | 265 | bounds, memory; overflow wraps |
| 28 | Haxe | haxe --cpp (hxcpp) | 331.1 | 329.3 | 0% | 68048 | 840 | 340 | bounds (checked), memory (GC), null-checked at run time; Int wraps; native C++ via hxcpp |
| 29 | OCaml | ocamlopt | 340.2 | 339.5 | 0% | 112224 | 1257 | 209 | bounds, memory; integers 63-bit and wrap |
| 30 | Ruby | ruby | 348.6 | 347.7 | 2% | 137264 |  |  | bounds, memory; integers do not overflow |
|  | JavaScript | node | 363.9 | 360.8 | 1% | 304192 |  |  | bounds, memory; numbers are doubles |
| 31 | Kotlin | kotlinc + java | 378.8 | 377.3 | 0% | 288112 |  | 2932 | bounds, memory, null checks; overflow wraps |
| 32 | Java | javac + java | 381.2 | 379.6 | 0% | 221024 |  | 352 | bounds, memory; overflow wraps |
| 33 | Chapel | chpl --fast | 381.3 | 378.0 | 0% | 22624 | 992 | 5548 | none (--fast turns off bounds, nil and overflow checks) |
|  | TypeScript | deno | 419.2 | 409.7 | 3% | 274144 |  |  | bounds, memory; numbers are doubles |
| 34 | Swift | swiftc -O | 476.7 | 475.1 | 0% | 182176 | 58 | 790 | overflow, bounds, memory |
|  | C++ | clang++ -O2 -fsanitize=address,undefined | 481.6 | 480.3 | 0% | 28368 | 185 | 1230 | overflow, bounds, memory (sanitizers, run time) |
| 35 | Julia | julia | 519.0 | 513.0 | 0% | 249792 |  |  | bounds, memory; integers wrap at 64 bits |
| 36 | Scala | scala-cli + java | 523.7 | 509.4 | 2% | 220752 |  | 3620 | bounds, memory; overflow wraps |
| 37 | Forth | gforth-fast | 526.7 | 525.8 | 0% | 16736 |  |  | none (no bounds or type checks; raw memory access) |
| 38 | Objective-C | clang -O2 -fobjc-arc | 564.7 | 563.6 | 0% | 72384 | 51 | 301 | none (ARC reclaims memory; no overflow or bounds checks) |
| 39 | Haskell | ghc -O2 | 603.6 | 594.1 | 1% | 39856 | 21076 | 151 | bounds (except unsafeRead/unsafeWrite in nbody), memory; Int wraps at 64 bits |
| 40 | Erlang | erlc + erl | 652.7 | 643.4 | 1% | 502240 |  | 200 | bounds, memory; integers do not overflow (bignums); no shared mutable state |
| 41 | Pony | ponyc (release) | 697.3 | 669.9 | 2% | 261184 | 442 | 4914 | bounds (partial array access), memory (GC), data races refused at compile time by reference capabilities; integer overflow wraps |
| 42 | Elixir | elixirc + elixir | 735.7 | 733.2 | 0% | 512304 |  | 338 | bounds, memory; integers do not overflow (bignums); no shared mutable state |
| 43 | Koka | koka -O2 | 737.2 | 735.7 | 0% | 38272 | 1430 | 1266 | bounds, memory (Perceus reference counting); integers do not overflow (bigint) |
| 44 | Racket | raco exe | 774.8 | 772.2 | 0% | 498272 | 55517 | 947 | bounds, memory; integers do not overflow (bignums); flonum ops unchecked-free |
| 45 | Groovy | groovyc + java (@CompileStatic) | 807.5 | 800.6 | 1% | 292944 |  | 956 | bounds, memory, null checks; overflow wraps |
| 46 | Tcl | tclsh | 965.4 | 963.6 | 1% | 235792 |  |  | bounds (errors), memory; integers do not overflow (bignums); everything is a string |
| 47 | Dart | dart compile exe | 970.9 | 964.3 | 1% | 136976 | 5662 | 788 | bounds, memory, null safety; overflow wraps (64-bit ints) |
| 48 | Clojure | clojure | 1077.0 | 1058.9 | 1% | 371760 |  |  | bounds, memory; arithmetic on longs throws on overflow |
| 49 | Guile | guile | 1190.1 | 1185.4 | 0% | 72240 |  |  | bounds, memory; integers do not overflow |
| 50 | Scheme (CHICKEN) | csc -O3 | 1305.0 | 1302.6 | 0% | 100304 | 69 | 305 | bounds, type, memory; integers overflow into flonums |
| 51 | R | Rscript | 1493.7 | 1487.7 | 0% | 157296 |  |  | bounds, memory; numbers are doubles (no integer wrap) |
| 52 | Gleam | gleam export erlang-shipment | 2059.5 | 2044.0 | 1% | 608656 |  | 403 | types checked at compile time, memory; integers do not overflow on the BEAM; no shared mutable state |
| 53 | Idris 2 | idris2 (Chez) | 2151.6 | 2150.1 | 0% | 50784 | 0 | 585 | bounds, memory; Int wraps at 64 bits; Integer does not overflow |
| 54 | Prolog | swipl -O (saved state) | 2884.4 | 2882.6 | 0% | 1806944 | 248 | 150 | bounds, memory; integers do not overflow (bignums); dynamic types |
|  | Nazm | nazm run (interpreter) | 232173.5 | 231854.2 | 0% | 54400 |  |  | as above |

## nbody (55 languages)

| rank | language | variant | median ms | min ms | spread | RSS KiB | binary KiB | build ms | safety |
|---:|---|---|---:|---:|---:|---:|---:|---:|---|
| 1 | Rust | rustc -C opt-level=3 | 153.6 | 153.4 | 0% | 1632 | 470 | 178 | bounds, memory, races (compile time); overflow wraps |
|  | Rust | rustc -C opt-level=3 -C overflow-checks=on | 153.7 | 153.4 | 0% | 1616 | 470 | 179 | overflow, bounds, memory, races (compile time) |
| 2 | Zig | zig build-exe -O ReleaseSafe | 160.0 | 159.8 | 0% | 1792 | 533 | 8580 | overflow, bounds |
|  | Zig | zig build-exe -O ReleaseFast | 160.2 | 159.8 | 0% | 1632 | 404 | 7461 | none |
| 3 | Chapel | chpl --fast | 191.6 | 190.6 | 1% | 20048 | 932 | 4987 | none (--fast turns off bounds, nil and overflow checks) |
| 4 | Nazm | nazm build --opt-level 2 | 228.1 | 226.7 | 1% | 1440 | 50 | 710 | overflow, bounds, memory; races refused at compile time |
|  | Nazm | nazm build --opt-level 2 (user cache warm) | 228.4 | 226.6 | 0% | 1440 | 50 | 735 | as above |
| 5 | Nim | nim c -d:release | 235.4 | 235.0 | 0% | 1568 | 91 | 828 | overflow, bounds, memory (ORC); checks stay on in release |
| 6 | D | ldc2 -O3 | 238.8 | 238.4 | 0% | 2320 | 1192 | 846 | bounds checks on (no -release); integer overflow wraps; GC memory |
| 7 | C | clang -O2 | 286.7 | 286.3 | 0% | 1456 | 49 | 85 | none |
| 8 | C++ | clang++ -O2 | 287.1 | 286.7 | 0% | 1472 | 49 | 291 | none |
| 9 | Objective-C | clang -O2 -fobjc-arc | 288.2 | 287.8 | 0% | 4720 | 49 | 312 | none (ARC reclaims memory; no overflow or bounds checks) |
| 10 | C3 | c3c -O3 --safe=yes | 290.3 | 289.8 | 0% | 1568 | 175 | 1194 | bounds, null, contracts (run time); integer overflow wraps; manual memory |
| 11 | Go | go build | 293.7 | 293.1 | 0% | 4000 | 2374 | 58 | bounds, memory; overflow wraps; races only under -race |
| 12 | Haxe | haxe --cpp (hxcpp) | 300.6 | 299.6 | 0% | 6848 | 824 | 329 | bounds (checked), memory (GC), null-checked at run time; Int wraps; native C++ via hxcpp |
| 13 | Vala | valac -X -O2 | 300.9 | 299.9 | 1% | 5456 | 34 | 195 | none beyond GLib asserts (no bounds checks); reference-counted memory; C integers wrap |
| 14 | Fortran | gfortran -O2 | 304.3 | 301.4 | 1% | 1872 | 34 | 153 | none |
| 15 | Goose | goose build | 308.5 | 307.4 | 0% | 1600 | 108 | 195 | bounds (BCE removes provable ones), memory (scoped data stacks, no free); signed overflow wraps (checked only with --debug) |
|  | Fortran | gfortran -O2 -fcheck=all -ftrapv | 311.8 | 310.3 | 0% | 1888 | 34 | 166 | overflow, bounds (run time) |
| 16 | Ada | gnatmake -O2 | 328.9 | 328.3 | 0% | 1696 | 567 | 967 | overflow, bounds (GNAT's default checks) |
|  | C++ | clang++ -O2 -fsanitize=address,undefined | 347.8 | 347.5 | 0% | 26752 | 50 | 302 | overflow, bounds, memory (sanitizers, run time) |
|  | C | clang -O2 -fsanitize=address,undefined | 356.2 | 355.6 | 0% | 26816 | 50 | 99 | overflow, bounds, memory (sanitizers, run time) |
| 17 | Java | javac + java | 381.2 | 378.8 | 1% | 45520 |  | 326 | bounds, memory; overflow wraps |
| 18 | Dart | dart compile exe | 381.5 | 380.1 | 1% | 12048 | 5582 | 763 | bounds, memory, null safety; overflow wraps (64-bit ints) |
| 19 | OCaml | ocamlopt | 389.6 | 388.9 | 0% | 4544 | 1013 | 213 | bounds, memory; integers 63-bit and wrap |
| 20 | Kotlin | kotlinc + java | 394.4 | 389.2 | 1% | 46496 |  | 3199 | bounds, memory, null checks; overflow wraps |
| 21 | Common Lisp | sbcl (save-lisp-and-die) | 398.6 | 397.5 | 0% | 41456 | 36870 | 221 | overflow (integers are bignums), bounds, memory; type checks at default safety |
| 22 | C# | dotnet build -c Release | 408.5 | 406.0 | 1% | 41136 | 70 | 227 | bounds, memory; overflow wraps |
| 23 | TypeScript | bun | 433.3 | 432.2 | 0% | 33136 |  |  | bounds, memory; numbers are doubles |
| 24 | JavaScript | bun | 433.6 | 432.9 | 0% | 33760 |  |  | bounds, memory; numbers are doubles |
|  | JavaScript | node | 442.5 | 440.6 | 1% | 51792 |  |  | bounds, memory; numbers are doubles |
| 25 | Crystal | crystal --release | 498.6 | 498.1 | 0% | 3472 | 737 | 755 | bounds, integer overflow raises, nil-checked types; GC memory |
| 26 | Scala | scala-cli + java | 512.3 | 510.4 | 0% | 101712 |  | 3701 | bounds, memory; overflow wraps |
| 27 | Pascal | fpc -O3 | 541.8 | 541.1 | 0% | 2048 | 1305 | 119 | none (range and overflow checks off by default) |
| 28 | F# | dotnet build -c Release (F#) | 579.7 | 565.8 | 0% | 41168 |  | 349 | bounds, memory; overflow wraps |
| 29 | LuaJIT | luajit | 597.1 | 596.6 | 0% | 2016 |  |  | bounds, memory; numbers are doubles |
| 30 | Groovy | groovyc + java (@CompileStatic) | 615.3 | 613.6 | 1% | 79856 |  | 1023 | bounds, memory, null checks; overflow wraps |
| 31 | Haskell | ghc -O2 | 642.6 | 641.1 | 0% | 12000 | 13251 | 151 | bounds (except unsafeRead/unsafeWrite in nbody), memory; Int wraps at 64 bits |
| 32 | Swift | swiftc -O | 701.7 | 697.5 | 0% | 4816 | 56 | 657 | overflow, bounds, memory |
| 33 | Odin | odin -o:speed | 980.8 | 979.4 | 0% | 1584 | 260 | 2138 | bounds checks on; integer overflow wraps; manual memory (no GC) |
| 34 | Standard ML | mlton | 988.6 | 987.6 | 0% | 1632 | 143 | 1973 | overflow (raises Overflow), bounds, memory; static types |
| 35 | Racket | raco exe | 1121.5 | 1118.8 | 0% | 81568 | 55082 | 885 | bounds, memory; integers do not overflow (bignums); flonum ops unchecked-free |
| 36 | Clojure | clojure | 1141.0 | 1114.1 | 1% | 192816 |  |  | bounds, memory; arithmetic on longs throws on overflow |
| 37 | Julia | julia | 1339.2 | 1335.5 | 0% | 237952 |  |  | bounds, memory; integers wrap at 64 bits |
| 38 | Pony | ponyc (release) | 1340.7 | 1329.5 | 0% | 4368 | 340 | 4530 | bounds (partial array access), memory (GC), data races refused at compile time by reference capabilities; integer overflow wraps |
| 39 | Python | pypy3 | 1401.0 | 1395.2 | 0% | 33456 |  |  | bounds, memory; integers do not overflow (bignums) |
| 40 | V | v -prod | 2404.8 | 2402.6 | 1% | 2592 | 206 | 244 | bounds checks on; integer overflow wraps; Boehm GC by default |
|  | TypeScript | deno | 2620.5 | 2611.8 | 0% | 53296 |  |  | bounds, memory; numbers are doubles |
| 41 | Idris 2 | idris2 (Chez) | 7083.1 | 7071.7 | 0% | 50784 | 0 | 512 | bounds, memory; Int wraps at 64 bits; Integer does not overflow |
| 42 | Erlang | erlc + erl | 7152.1 | 7034.4 | 2% | 72656 |  | 219 | bounds, memory; integers do not overflow (bignums); no shared mutable state |
| 43 | Koka | koka -O2 | 7663.8 | 7640.0 | 0% | 2832 | 1521 | 1889 | bounds, memory (Perceus reference counting); integers do not overflow (bigint) |
| 44 | Gleam | gleam export erlang-shipment | 10673.7 | 10657.4 | 0% | 73328 |  | 404 | types checked at compile time, memory; integers do not overflow on the BEAM; no shared mutable state |
| 45 | Elixir | elixirc + elixir | 11478.9 | 11385.4 | 0% | 79840 |  | 365 | bounds, memory; integers do not overflow (bignums); no shared mutable state |
| 46 | Lua | lua | 11898.1 | 11894.0 | 0% | 1776 |  |  | bounds, memory; numbers are doubles or 64-bit integers (wrap) |
| 47 | Forth | gforth-fast | 12544.2 | 12539.4 | 0% | 2416 |  |  | none (no bounds or type checks; raw memory access) |
| 48 | PHP | php | 15143.3 | 15093.2 | 0% | 25040 |  |  | bounds (warning, null), memory; integers promote to floats on overflow |
| 49 | Scheme (CHICKEN) | csc -O3 | 18533.6 | 18515.0 | 0% | 23024 | 86 | 371 | bounds, type, memory; integers overflow into flonums |
|  | Python | python3 | 23704.2 | 23481.0 | 0% | 13312 |  |  | bounds, memory; integers do not overflow |
| 50 | Guile | guile | 24356.6 | 24326.5 | 0% | 19184 |  |  | bounds, memory; integers do not overflow |
| 51 | Ruby | ruby | 34378.0 | 33954.6 | 0% | 17728 |  |  | bounds, memory; integers do not overflow |
| 52 | Prolog | swipl -O (saved state) | 39508.7 | 39432.5 | 0% | 39808 | 246 | 147 | bounds, memory; integers do not overflow (bignums); dynamic types |
| 53 | Perl | perl | 41994.9 | 41951.9 | 0% | 4848 |  |  | bounds, memory; integers promote to doubles |
| 54 | R | Rscript | 48010.1 | 47947.2 | 0% | 93360 |  |  | bounds, memory; numbers are doubles (no integer wrap) |
| 55 | Tcl | tclsh | 86445.8 | 86376.1 | 0% | 9360 |  |  | bounds (errors), memory; integers do not overflow (bignums); everything is a string |

## bintrees (55 languages)

| rank | language | variant | median ms | min ms | spread | RSS KiB | binary KiB | build ms | safety |
|---:|---|---|---:|---:|---:|---:|---:|---:|---|
| 1 | Goose | goose build | 186.5 | 185.9 | 0% | 13840 | 108 | 137 | bounds (BCE removes provable ones), memory (scoped data stacks, no free); signed overflow wraps (checked only with --debug) |
| 2 | Kotlin | kotlinc + java | 332.8 | 323.2 | 1% | 262224 |  | 2955 | bounds, memory, null checks; overflow wraps |
| 3 | Java | javac + java | 340.1 | 321.1 | 5% | 408080 |  | 325 | bounds, memory; overflow wraps |
| 4 | Haskell | ghc -O2 | 375.2 | 362.9 | 1% | 42608 | 13252 | 151 | bounds (except unsafeRead/unsafeWrite in nbody), memory; Int wraps at 64 bits |
| 5 | Scala | scala-cli + java | 415.9 | 404.1 | 1% | 449872 |  | 3640 | bounds, memory; overflow wraps |
| 6 | Koka | koka -O2 | 473.2 | 472.5 | 0% | 27296 | 1307 | 754 | bounds, memory (Perceus reference counting); integers do not overflow (bigint) |
| 7 | Dart | dart compile exe | 503.5 | 502.3 | 0% | 88736 | 5582 | 756 | bounds, memory, null safety; overflow wraps (64-bit ints) |
| 8 | OCaml | ocamlopt | 514.5 | 514.1 | 0% | 26032 | 1012 | 204 | bounds, memory; integers 63-bit and wrap |
| 9 | TypeScript | bun | 556.0 | 551.3 | 1% | 207616 |  |  | bounds, memory; numbers are doubles |
| 10 | JavaScript | bun | 558.9 | 554.1 | 0% | 216624 |  |  | bounds, memory; numbers are doubles |
| 11 | Common Lisp | sbcl (save-lisp-and-die) | 567.1 | 564.3 | 0% | 132256 | 36934 | 207 | overflow (integers are bignums), bounds, memory; type checks at default safety |
| 12 | Haxe | haxe --cpp (hxcpp) | 599.9 | 595.6 | 0% | 98992 | 824 | 324 | bounds (checked), memory (GC), null-checked at run time; Int wraps; native C++ via hxcpp |
| 13 | Gleam | gleam export erlang-shipment | 625.1 | 621.9 | 0% | 200176 |  | 405 | types checked at compile time, memory; integers do not overflow on the BEAM; no shared mutable state |
|  | JavaScript | node | 668.2 | 664.6 | 0% | 448992 |  |  | bounds, memory; numbers are doubles |
| 14 | Elixir | elixirc + elixir | 708.3 | 706.3 | 0% | 186320 |  | 348 | bounds, memory; integers do not overflow (bignums); no shared mutable state |
| 15 | Racket | raco exe | 723.5 | 713.4 | 0% | 143360 | 55001 | 865 | bounds, memory; integers do not overflow (bignums); flonum ops unchecked-free |
| 16 | Groovy | groovyc + java (@CompileStatic) | 796.3 | 793.6 | 0% | 595536 |  | 953 | bounds, memory, null checks; overflow wraps |
|  | TypeScript | deno | 823.2 | 801.6 | 1% | 252064 |  |  | bounds, memory; numbers are doubles |
| 17 | Julia | julia | 832.7 | 831.1 | 0% | 259360 |  |  | bounds, memory; integers wrap at 64 bits |
| 18 | Go | go build | 869.4 | 865.0 | 0% | 40176 | 2373 | 58 | bounds, memory; overflow wraps; races only under -race |
| 19 | Erlang | erlc + erl | 887.9 | 874.7 | 1% | 200576 |  | 203 | bounds, memory; integers do not overflow (bignums); no shared mutable state |
| 20 | Crystal | crystal --release | 927.2 | 920.8 | 0% | 68544 | 423 | 603 | bounds, integer overflow raises, nil-checked types; GC memory |
| 21 | Python | pypy3 | 943.7 | 931.0 | 0% | 77648 |  |  | bounds, memory; integers do not overflow (bignums) |
| 22 | Standard ML | mlton | 955.6 | 953.3 | 0% | 123168 | 126 | 1876 | overflow (raises Overflow), bounds, memory; static types |
| 23 | Clojure | clojure | 1005.8 | 998.8 | 0% | 499632 |  |  | bounds, memory; arithmetic on longs throws on overflow |
| 24 | Fortran | gfortran -O2 | 1114.5 | 1112.9 | 0% | 18368 | 34 | 221 | none |
| 25 | C | clang -O2 | 1157.4 | 1156.2 | 0% | 17968 | 33 | 71 | none |
|  | Fortran | gfortran -O2 -fcheck=all -ftrapv | 1175.1 | 1173.5 | 0% | 18384 | 35 | 228 | overflow, bounds (run time) |
| 26 | C# | dotnet build -c Release | 1187.5 | 1180.0 | 0% | 113920 | 70 | 326 | bounds, memory; overflow wraps |
| 27 | Ada | gnatmake -O2 | 1210.7 | 1209.3 | 0% | 18160 | 444 | 1138 | overflow, bounds (GNAT's default checks) |
| 28 | Nim | nim c -d:release | 1221.7 | 1220.5 | 0% | 68176 | 92 | 827 | overflow, bounds, memory (ORC); checks stay on in release |
| 29 | V | v -prod | 1245.4 | 1240.0 | 0% | 74944 | 171 | 240 | bounds checks on; integer overflow wraps; Boehm GC by default |
| 30 | Zig | zig build-exe -O ReleaseFast | 1263.7 | 1263.1 | 0% | 18144 | 404 | 7313 | none |
| 31 | Guile | guile | 1311.1 | 1308.6 | 0% | 44704 |  |  | bounds, memory; integers do not overflow |
| 32 | Nazm | nazm build --opt-level 2 (user cache warm) | 1326.0 | 1323.5 | 0% | 45360 | 67 | 717 | as above |
|  | Nazm | nazm build --opt-level 2 | 1326.5 | 1324.1 | 0% | 45360 | 67 | 739 | overflow, bounds, memory; races refused at compile time |
| 33 | Rust | rustc -C opt-level=3 | 1333.1 | 1326.7 | 2% | 18144 | 435 | 156 | bounds, memory, races (compile time); overflow wraps |
|  | Rust | rustc -C opt-level=3 -C overflow-checks=on | 1360.9 | 1358.8 | 0% | 18176 | 436 | 158 | overflow, bounds, memory, races (compile time) |
| 34 | Pascal | fpc -O3 | 1387.1 | 1385.2 | 1% | 34896 | 1263 | 114 | none (range and overflow checks off by default) |
| 35 | F# | dotnet build -c Release (F#) | 1458.2 | 1445.3 | 0% | 114944 |  | 258 | bounds, memory; overflow wraps |
| 36 | C++ | clang++ -O2 | 1475.8 | 1474.8 | 0% | 17968 | 33 | 228 | none |
| 37 | Odin | odin -o:speed | 1727.5 | 1726.1 | 0% | 34528 | 260 | 2173 | bounds checks on; integer overflow wraps; manual memory (no GC) |
| 38 | C3 | c3c -O3 --safe=yes | 1802.7 | 1800.3 | 0% | 18080 | 176 | 1174 | bounds, null, contracts (run time); integer overflow wraps; manual memory |
| 39 | D | ldc2 -O3 | 1885.2 | 1881.3 | 0% | 76512 | 1167 | 702 | bounds checks on (no -release); integer overflow wraps; GC memory |
| 40 | Idris 2 | idris2 (Chez) | 1960.8 | 1954.6 | 0% | 71712 | 0 | 502 | bounds, memory; Int wraps at 64 bits; Integer does not overflow |
| 41 | Pony | ponyc (release) | 2036.5 | 2027.1 | 0% | 2239056 | 327 | 1584 | bounds (partial array access), memory (GC), data races refused at compile time by reference capabilities; integer overflow wraps |
| 42 | Chapel | chpl --fast | 2124.8 | 2120.7 | 0% | 58320 | 930 | 4819 | none (--fast turns off bounds, nil and overflow checks) |
| 43 | Swift | swiftc -O | 2243.0 | 2240.6 | 0% | 34640 | 54 | 470 | overflow, bounds, memory |
| 44 | LuaJIT | luajit | 3343.8 | 3334.0 | 1% | 293440 |  |  | bounds, memory; numbers are doubles |
| 45 | Vala | valac -X -O2 | 3358.9 | 3356.4 | 0% | 54976 | 35 | 187 | none beyond GLib asserts (no bounds checks); reference-counted memory; C integers wrap |
| 46 | Forth | gforth-fast | 3484.3 | 3458.1 | 0% | 18880 |  |  | none (no bounds or type checks; raw memory access) |
|  | Zig | zig build-exe -O ReleaseSafe | 3709.0 | 3701.0 | 0% | 26336 | 517 | 8377 | overflow, bounds |
| 47 | PHP | php | 4191.1 | 4155.0 | 1% | 141840 |  |  | bounds (warning, null), memory; integers promote to floats on overflow |
| 48 | Scheme (CHICKEN) | csc -O3 | 4207.5 | 4185.5 | 1% | 199232 | 68 | 285 | bounds, type, memory; integers overflow into flonums |
| 49 | Ruby | ruby | 4998.5 | 4965.1 | 1% | 42304 |  |  | bounds, memory; integers do not overflow |
| 50 | Prolog | swipl -O (saved state) | 5356.4 | 5342.2 | 0% | 91968 | 245 | 146 | bounds, memory; integers do not overflow (bignums); dynamic types |
|  | Python | python3 | 5492.0 | 5470.3 | 0% | 45776 |  |  | bounds, memory; integers do not overflow |
| 51 | Objective-C | clang -O2 -fobjc-arc | 6354.5 | 6351.5 | 0% | 37664 | 50 | 301 | none (ARC reclaims memory; no overflow or bounds checks) |
| 52 | Lua | lua | 7924.2 | 7909.1 | 0% | 208848 |  |  | bounds, memory; numbers are doubles or 64-bit integers (wrap) |
|  | C | clang -O2 -fsanitize=address,undefined | 15677.1 | 15510.7 | 1% | 1350704 | 50 | 77 | overflow, bounds, memory (sanitizers, run time) |
|  | C++ | clang++ -O2 -fsanitize=address,undefined | 16758.1 | 16508.6 | 0% | 1367072 | 51 | 244 | overflow, bounds, memory (sanitizers, run time) |
| 53 | Perl | perl | 21818.3 | 21790.0 | 0% | 104144 |  |  | bounds, memory; integers promote to doubles |
| 54 | Tcl | tclsh | 25374.5 | 25366.7 | 0% | 106608 |  |  | bounds (errors), memory; integers do not overflow (bignums); everything is a string |
| 55 | R | Rscript | 33876.4 | 33863.5 | 0% | 264544 |  |  | bounds, memory; numbers are doubles (no integer wrap) |

## primes W=1 (11 languages)

| rank | language | variant | median ms | min ms | spread | RSS KiB | binary KiB | build ms | safety |
|---:|---|---|---:|---:|---:|---:|---:|---:|---|
| 1 | Go | go build | 144.7 | 144.0 | 0% | 4176 | 2373 | 58 | bounds, memory; overflow wraps; races only under -race |
| 2 | Crystal | crystal --release | 152.5 | 152.0 | 0% | 3280 | 424 | 604 | bounds, integer overflow raises, nil-checked types; GC memory |
| 3 | Swift | swiftc -O | 154.5 | 154.2 | 0% | 1984 | 56 | 475 | overflow, bounds, memory |
| 4 | Rust | rustc -C opt-level=3 -C overflow-checks=on | 166.5 | 166.3 | 0% | 1632 | 483 | 224 | overflow, bounds, memory, races (compile time) |
| 5 | Nazm | nazm build --opt-level 2 | 172.7 | 172.4 | 0% | 1744 | 71 | 797 | overflow, bounds, memory; races refused at compile time |
|  | Nazm | nazm build --opt-level 2 (user cache warm) | 172.8 | 172.2 | 0% | 1744 | 71 | 748 | as above |
| 6 | C | clang -O2 | 175.8 | 175.4 | 0% | 1456 | 33 | 74 | none |
| 7 | C++ | clang++ -O2 | 176.3 | 175.9 | 0% | 1504 | 38 | 592 | none |
| 8 | Haskell | ghc -O2 | 181.8 | 178.5 | 1% | 11600 | 13107 | 151 | bounds (except unsafeRead/unsafeWrite in nbody), memory; Int wraps at 64 bits |
|  | Rust | rustc -C opt-level=3 | 191.2 | 190.6 | 0% | 1648 | 483 | 222 | bounds, memory, races (compile time); overflow wraps |
|  | C | clang -O2 -fsanitize=address,undefined | 197.6 | 197.2 | 0% | 26784 | 51 | 82 | overflow, bounds, memory (sanitizers, run time) |
|  | C++ | clang++ -O2 -fsanitize=address,undefined | 198.9 | 198.2 | 0% | 26944 | 93 | 790 | overflow, bounds, memory (sanitizers, run time) |
| 9 | Java | javac + java | 207.4 | 206.6 | 0% | 39344 |  | 316 | bounds, memory; overflow wraps |
| 10 | C# | dotnet build -c Release | 210.3 | 208.5 | 1% | 41280 | 70 | 230 | bounds, memory; overflow wraps |
| 11 | Erlang | erlc + erl | 882.9 | 874.0 | 1% | 73008 |  | 201 | bounds, memory; integers do not overflow (bignums); no shared mutable state |

## primes W=2 (11 languages)

| rank | language | variant | median ms | min ms | spread | RSS KiB | binary KiB | build ms | safety |
|---:|---|---|---:|---:|---:|---:|---:|---:|---|
| 1 | Go | go build | 73.6 | 73.4 | 0% | 4096 | 2373 | 58 | bounds, memory; overflow wraps; races only under -race |
| 2 | Swift | swiftc -O | 78.6 | 78.3 | 1% | 2000 | 56 | 475 | overflow, bounds, memory |
| 3 | Rust | rustc -C opt-level=3 -C overflow-checks=on | 84.5 | 84.3 | 0% | 1648 | 483 | 224 | overflow, bounds, memory, races (compile time) |
| 4 | Nazm | nazm build --opt-level 2 | 87.4 | 87.0 | 0% | 1760 | 71 | 797 | overflow, bounds, memory; races refused at compile time |
|  | Nazm | nazm build --opt-level 2 (user cache warm) | 87.5 | 87.2 | 0% | 1760 | 71 | 748 | as above |
| 5 | C | clang -O2 | 89.0 | 88.8 | 0% | 1472 | 33 | 74 | none |
| 6 | C++ | clang++ -O2 | 89.1 | 88.7 | 0% | 1520 | 38 | 592 | none |
|  | Rust | rustc -C opt-level=3 | 96.6 | 96.3 | 0% | 1648 | 483 | 222 | bounds, memory, races (compile time); overflow wraps |
|  | C | clang -O2 -fsanitize=address,undefined | 105.8 | 105.4 | 0% | 26832 | 51 | 82 | overflow, bounds, memory (sanitizers, run time) |
|  | C++ | clang++ -O2 -fsanitize=address,undefined | 106.0 | 105.5 | 0% | 26976 | 93 | 790 | overflow, bounds, memory (sanitizers, run time) |
| 7 | Java | javac + java | 121.5 | 121.2 | 0% | 39424 |  | 316 | bounds, memory; overflow wraps |
| 8 | C# | dotnet build -c Release | 121.7 | 120.7 | 0% | 41456 | 70 | 230 | bounds, memory; overflow wraps |
| 9 | Crystal | crystal --release | 152.4 | 151.9 | 0% | 3312 | 424 | 604 | bounds, integer overflow raises, nil-checked types; GC memory |
| 10 | Haskell | ghc -O2 | 184.0 | 178.1 | 3% | 11600 | 13107 | 151 | bounds (except unsafeRead/unsafeWrite in nbody), memory; Int wraps at 64 bits |
| 11 | Erlang | erlc + erl | 500.9 | 499.3 | 2% | 72224 |  | 201 | bounds, memory; integers do not overflow (bignums); no shared mutable state |

## primes W=4 (11 languages)

| rank | language | variant | median ms | min ms | spread | RSS KiB | binary KiB | build ms | safety |
|---:|---|---|---:|---:|---:|---:|---:|---:|---|
| 1 | Go | go build | 38.3 | 38.0 | 0% | 4144 | 2373 | 58 | bounds, memory; overflow wraps; races only under -race |
| 2 | Swift | swiftc -O | 40.6 | 40.5 | 1% | 2032 | 56 | 475 | overflow, bounds, memory |
| 3 | Rust | rustc -C opt-level=3 -C overflow-checks=on | 43.4 | 43.2 | 0% | 1696 | 483 | 224 | overflow, bounds, memory, races (compile time) |
| 4 | Nazm | nazm build --opt-level 2 (user cache warm) | 44.7 | 44.6 | 0% | 1792 | 71 | 748 | as above |
|  | Nazm | nazm build --opt-level 2 | 44.7 | 44.6 | 0% | 1792 | 71 | 797 | overflow, bounds, memory; races refused at compile time |
| 5 | C | clang -O2 | 45.4 | 45.1 | 0% | 1504 | 33 | 74 | none |
| 6 | C++ | clang++ -O2 | 45.5 | 45.3 | 0% | 1552 | 38 | 592 | none |
|  | Rust | rustc -C opt-level=3 | 49.4 | 49.3 | 0% | 1680 | 483 | 222 | bounds, memory, races (compile time); overflow wraps |
|  | C | clang -O2 -fsanitize=address,undefined | 59.9 | 59.7 | 0% | 26864 | 51 | 82 | overflow, bounds, memory (sanitizers, run time) |
|  | C++ | clang++ -O2 -fsanitize=address,undefined | 60.3 | 60.1 | 0% | 27088 | 93 | 790 | overflow, bounds, memory (sanitizers, run time) |
| 7 | C# | dotnet build -c Release | 78.2 | 77.5 | 0% | 41520 | 70 | 230 | bounds, memory; overflow wraps |
| 8 | Java | javac + java | 80.4 | 79.0 | 0% | 39696 |  | 316 | bounds, memory; overflow wraps |
| 9 | Crystal | crystal --release | 145.3 | 141.8 | 1% | 3344 | 424 | 604 | bounds, integer overflow raises, nil-checked types; GC memory |
| 10 | Haskell | ghc -O2 | 184.8 | 178.9 | 1% | 11600 | 13107 | 151 | bounds (except unsafeRead/unsafeWrite in nbody), memory; Int wraps at 64 bits |
| 11 | Erlang | erlc + erl | 328.7 | 310.9 | 1% | 72112 |  | 201 | bounds, memory; integers do not overflow (bignums); no shared mutable state |

## primes W=8 (11 languages)

| rank | language | variant | median ms | min ms | spread | RSS KiB | binary KiB | build ms | safety |
|---:|---|---|---:|---:|---:|---:|---:|---:|---|
| 1 | Go | go build | 20.9 | 20.7 | 0% | 4640 | 2373 | 58 | bounds, memory; overflow wraps; races only under -race |
| 2 | Swift | swiftc -O | 22.1 | 21.9 | 0% | 2144 | 56 | 475 | overflow, bounds, memory |
| 3 | Rust | rustc -C opt-level=3 -C overflow-checks=on | 23.0 | 22.8 | 0% | 1760 | 483 | 224 | overflow, bounds, memory, races (compile time) |
| 4 | Nazm | nazm build --opt-level 2 (user cache warm) | 23.4 | 23.3 | 0% | 1856 | 71 | 748 | as above |
|  | Nazm | nazm build --opt-level 2 | 23.5 | 23.3 | 1% | 1856 | 71 | 797 | overflow, bounds, memory; races refused at compile time |
| 5 | C | clang -O2 | 23.8 | 23.7 | 0% | 1584 | 33 | 74 | none |
|  | Rust | rustc -C opt-level=3 | 26.0 | 25.9 | 0% | 1760 | 483 | 222 | bounds, memory, races (compile time); overflow wraps |
| 6 | C++ | clang++ -O2 | 26.0 | 25.9 | 0% | 1600 | 38 | 592 | none |
|  | C | clang -O2 -fsanitize=address,undefined | 38.0 | 37.8 | 0% | 27120 | 51 | 82 | overflow, bounds, memory (sanitizers, run time) |
|  | C++ | clang++ -O2 -fsanitize=address,undefined | 41.8 | 40.9 | 0% | 27280 | 93 | 790 | overflow, bounds, memory (sanitizers, run time) |
| 7 | C# | dotnet build -c Release | 60.2 | 59.0 | 1% | 41680 | 70 | 230 | bounds, memory; overflow wraps |
| 8 | Java | javac + java | 62.9 | 62.1 | 1% | 40304 |  | 316 | bounds, memory; overflow wraps |
| 9 | Crystal | crystal --release | 134.0 | 133.7 | 0% | 3408 | 424 | 604 | bounds, integer overflow raises, nil-checked types; GC memory |
| 10 | Haskell | ghc -O2 | 183.0 | 179.3 | 2% | 11600 | 13107 | 151 | bounds (except unsafeRead/unsafeWrite in nbody), memory; Int wraps at 64 bits |
| 11 | Erlang | erlc + erl | 227.4 | 221.4 | 1% | 73168 |  | 201 | bounds, memory; integers do not overflow (bignums); no shared mutable state |

## primes W=10 (11 languages)

| rank | language | variant | median ms | min ms | spread | RSS KiB | binary KiB | build ms | safety |
|---:|---|---|---:|---:|---:|---:|---:|---:|---|
| 1 | Go | go build | 25.3 | 25.1 | 1% | 4816 | 2373 | 58 | bounds, memory; overflow wraps; races only under -race |
| 2 | Swift | swiftc -O | 26.5 | 25.9 | 2% | 2224 | 56 | 475 | overflow, bounds, memory |
| 3 | Rust | rustc -C opt-level=3 -C overflow-checks=on | 26.6 | 26.3 | 1% | 1808 | 483 | 224 | overflow, bounds, memory, races (compile time) |
| 4 | Nazm | nazm build --opt-level 2 | 26.7 | 26.6 | 2% | 1936 | 71 | 797 | overflow, bounds, memory; races refused at compile time |
|  | Nazm | nazm build --opt-level 2 (user cache warm) | 26.7 | 26.6 | 2% | 1936 | 71 | 748 | as above |
| 5 | C | clang -O2 | 26.9 | 26.6 | 1% | 1600 | 33 | 74 | none |
|  | Rust | rustc -C opt-level=3 | 28.5~ | 28.3 | 32% | 1808 | 483 | 222 | bounds, memory, races (compile time); overflow wraps |
| 6 | C++ | clang++ -O2 | 29.8 | 29.4 | 0% | 1632 | 38 | 592 | none |
|  | C | clang -O2 -fsanitize=address,undefined | 40.4 | 40.1 | 0% | 27296 | 51 | 82 | overflow, bounds, memory (sanitizers, run time) |
|  | C++ | clang++ -O2 -fsanitize=address,undefined | 46.2 | 44.7 | 3% | 27648 | 93 | 790 | overflow, bounds, memory (sanitizers, run time) |
| 7 | C# | dotnet build -c Release | 63.7 | 61.5 | 8% | 41696 | 70 | 230 | bounds, memory; overflow wraps |
| 8 | Java | javac + java | 71.6 | 67.1 | 2% | 40496 |  | 316 | bounds, memory; overflow wraps |
| 9 | Crystal | crystal --release | 137.6 | 134.7 | 0% | 3440 | 424 | 604 | bounds, integer overflow raises, nil-checked types; GC memory |
| 10 | Haskell | ghc -O2 | 185.8 | 180.5 | 4% | 11616 | 13107 | 151 | bounds (except unsafeRead/unsafeWrite in nbody), memory; Int wraps at 64 bits |
| 11 | Erlang | erlc + erl | 224.4 | 218.2 | 3% | 72128 |  | 201 | bounds, memory; integers do not overflow (bignums); no shared mutable state |

