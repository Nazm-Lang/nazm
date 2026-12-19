%% Concurrency: memory per live task -- N processes (100,000 by default) all blocked on a receive at once;
%% main waits until every one has started, then releases them all and they end. Prints the started count.
%% Needs `erl +P 2000000`.
-module(idle).
-export([main/1]).

main(Args) ->
    N = case Args of [A | _] -> list_to_integer(A); _ -> 100000 end,
    Me = self(),
    Pids = [spawn(fun() -> Me ! started, receive go -> Me ! done end end) || _ <- lists:seq(1, N)],
    count(started, N),
    [P ! go || P <- Pids],
    count(done, N),
    io:format("~w~n", [N]),
    halt(0).

count(_, 0) -> ok;
count(Tag, N) -> receive Tag -> count(Tag, N - 1) end.
