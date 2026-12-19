:- initialization(main, main).

% a node is t(Left, Right); a leaf is t(nil, nil), so as many nodes are built as in C
make(0, t(nil, nil)) :- !.
make(D, t(L, R)) :- D1 is D - 1, make(D1, L), make(D1, R).

check(t(nil, nil), 1) :- !.
check(t(L, R), N) :- check(L, A), check(R, B), N is 1 + A + B.

trees(0, _, T, T) :- !.
trees(I, D, T0, T) :-
    make(D, Tree), check(Tree, C), T1 is T0 + C,
    I1 is I - 1, trees(I1, D, T1, T).

depths(D, Max, _) :- D > Max, !.
depths(D, Max, Min) :-
    Iter is 1 << (Max - D + Min),
    trees(Iter, D, 0, Total),
    format("~d\t trees of depth ~d\t check: ~d~n", [Iter, D, Total]),
    D2 is D + 2,
    depths(D2, Max, Min).

main :-
    current_prolog_flag(argv, Argv),
    (   Argv = [A|_] -> atom_number(A, N) ; N = 10 ),
    Min = 4,
    Max is max(N, Min + 2),
    Stretch is Max + 1,
    make(Stretch, S), check(S, SC),
    format("stretch tree of depth ~d\t check: ~d~n", [Stretch, SC]),
    make(Max, Long),
    depths(Min, Max, Min),
    check(Long, LC),
    format("long lived tree of depth ~d\t check: ~d~n", [Max, LC]).
