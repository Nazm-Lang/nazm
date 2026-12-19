-module(bintrees).
-export([main/1]).

make(0) -> leaf;
make(Depth) -> {make(Depth - 1), make(Depth - 1)}.

check(leaf) -> 1;
check({L, R}) -> 1 + check(L) + check(R).

trees(D, Max, _MinDepth, LongLived) when D > Max ->
    io:format("long lived tree of depth ~b\t check: ~b~n", [Max, check(LongLived)]);
trees(D, Max, MinDepth, LongLived) ->
    Iterations = 1 bsl (Max - D + MinDepth),
    Total = lists:sum([check(make(D)) || _ <- lists:seq(1, Iterations)]),
    io:format("~b\t trees of depth ~b\t check: ~b~n", [Iterations, D, Total]),
    trees(D + 2, Max, MinDepth, LongLived).

main(Args) ->
    MinDepth = 4,
    Max = max(case Args of [S] -> list_to_integer(S); _ -> 10 end, MinDepth + 2),
    Stretch = Max + 1,
    io:format("stretch tree of depth ~b\t check: ~b~n", [Stretch, check(make(Stretch))]),
    trees(MinDepth, Max, MinDepth, make(Max)),
    halt(0).
