%% The few Erlang calls Gleam's standard library has no wrapper for (the target is Erlang).
-module(bench_ffi).
-export([args/0, fmt9/1]).

%% The program's own arguments, those after `-extra` on the erl command line.
args() -> [unicode:characters_to_binary(A) || A <- init:get_plain_arguments()].

%% A float with nine decimals, as printf("%.9f").
fmt9(F) -> float_to_binary(F, [{decimals, 9}]).
