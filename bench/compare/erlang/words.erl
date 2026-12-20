-module(words).
-export([main/1]).

count(Word, Counts) -> maps:update_with(Word, fun(N) -> N + 1 end, 1, Counts).

before({W1, C1}, {W2, C2}) -> C1 > C2 orelse (C1 =:= C2 andalso W1 =< W2).

main([Path]) ->
    {ok, Text} = file:read_file(Path),
    Words = binary:split(Text, [<<" ">>, <<"\n">>], [global, trim_all]),
    Counts = lists:foldl(fun count/2, #{}, Words),
    Sorted = lists:sort(fun before/2, maps:to_list(Counts)),
    io:format("~b~n", [maps:size(Counts)]),
    [io:format("~s ~b~n", [W, N]) || {W, N} <- lists:sublist(Sorted, 10)],
    halt(0).
