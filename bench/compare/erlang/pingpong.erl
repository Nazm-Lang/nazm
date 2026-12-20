%% Concurrency: N round trips (100,000 by default) between two processes; prints the sum of the values
%% that came back. Messages are unbounded mailboxes (no capacity-1 channel); the exchange is lock-step
%% anyway, so at most one message is in flight each way.
-module(pingpong).
-export([main/1]).

main(Args) ->
    N = case Args of [A | _] -> list_to_integer(A); _ -> 100000 end,
    Me = self(),
    Echo = spawn(fun echo/0),
    spawn(fun() -> Me ! {out, client(Echo, 0, N, 0)} end),
    receive {out, S} -> io:format("~w~n", [S]) end,
    halt(0).

echo() ->
    receive
        {ping, From, V} -> From ! {pong, V + 1}, echo();
        stop -> ok
    end.

client(Echo, N, N, Sum) -> Echo ! stop, Sum;
client(Echo, I, N, Sum) ->
    Echo ! {ping, self(), I},
    receive {pong, V} -> client(Echo, I + 1, N, Sum + V) end.
