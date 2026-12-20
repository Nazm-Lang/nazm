%% Concurrency: P producers (8 by default) each send 1,000,000 / P integers to one consumer (main), which
%% sums them. The capacity-1,024 channel is modelled by credits: each producer may have at most
%% 1,024 / P values unacknowledged; the consumer acknowledges every value it takes (so at most 1,024
%% are in flight in total). A mailbox has no capacity of its own.
-module(fanin).
-export([main/1]).

main(Args) ->
    P = case Args of [A | _] -> list_to_integer(A); _ -> 8 end,
    Each = 1000000 div P,
    Window = max(1, 1024 div P),
    Me = self(),
    [spawn(fun() -> produce(Me, K * Each, K * Each + Each, Window) end) || K <- lists:seq(0, P - 1)],
    Sum = consume(P * Each, 0),
    io:format("~w~n", [Sum]),
    halt(0).

produce(_, I, End, _) when I >= End -> ok;
produce(Main, I, End, 0) -> receive ack -> produce(Main, I, End, 1) end;
produce(Main, I, End, Credit) ->
    Main ! {v, self(), I},
    produce(Main, I + 1, End, Credit - 1).

consume(0, Sum) -> Sum;
consume(Left, Sum) ->
    receive {v, From, V} -> From ! ack, consume(Left - 1, Sum + V) end.
