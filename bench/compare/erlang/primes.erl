-module(primes).
-export([main/1]).

is_prime(N) when N < 2 -> false;
is_prime(N) when N rem 2 =:= 0 -> N =:= 2;
is_prime(N) -> odd(N, 3).

odd(N, D) when D * D > N -> true;
odd(N, D) when N rem D =:= 0 -> false;
odd(N, D) -> odd(N, D + 2).

%% Blocks of 1,000 numbers below 3,000,000: block b is worker b mod W's.
count(B, _, Found) when B >= 3000 -> Found;
count(B, W, Found) -> count(B + W, W, Found + block(B * 1000, B * 1000 + 1000, 0)).

block(N, End, F) when N >= End -> F;
block(N, End, F) ->
    case is_prime(N) of true -> block(N + 1, End, F + 1); false -> block(N + 1, End, F) end.

main(Args) ->
    W = case Args of [A | _] -> list_to_integer(A); _ -> 1 end,
    Me = self(),
    [spawn(fun() -> Me ! {found, count(K, W, 0)} end) || K <- lists:seq(0, W - 1)],
    Total = collect(W, 0),
    io:format("~w~n", [Total]),
    halt(0).

collect(0, T) -> T;
collect(W, T) -> receive {found, F} -> collect(W - 1, T + F) end.
