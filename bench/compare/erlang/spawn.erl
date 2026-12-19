%% Concurrency: spawn N processes (1,000,000 by default), each adding 1 to a shared atomic counter;
%% main waits for every one, then prints the count. Needs `erl +P 2000000` (default limit is 262,144).
-module(spawn).
-export([main/1]).

main(Args) ->
    N = case Args of [A | _] -> list_to_integer(A); _ -> 1000000 end,
    C = atomics:new(1, []),
    Me = self(),
    launch(N, C, Me),
    wait(N),
    io:format("~w~n", [atomics:get(C, 1)]),
    halt(0).

launch(0, _, _) -> ok;
launch(N, C, Me) ->
    spawn(fun() -> atomics:add(C, 1, 1), Me ! done end),
    launch(N - 1, C, Me).

wait(0) -> ok;
wait(N) -> receive done -> wait(N - 1) end.
