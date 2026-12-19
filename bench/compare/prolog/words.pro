:- initialization(main, main).
:- use_module(library(assoc)).
:- use_module(library(readutil)).

count([], A, A).
count([W|Ws], A0, A) :-
    (   get_assoc(W, A0, C)
    ->  C1 is C + 1, put_assoc(W, A0, C1, A1)
    ;   put_assoc(W, A0, 1, A1)
    ),
    count(Ws, A1, A).

main :-
    current_prolog_flag(argv, [File|_]),
    read_file_to_string(File, Text, []),
    split_string(Text, " \n", "", Parts),
    exclude(==(""), Parts, Words),
    empty_assoc(A0),
    count(Words, A0, A),
    assoc_to_list(A, Pairs),
    length(Pairs, Distinct),
    findall(k(NC, W), (member(W-C, Pairs), NC is -C), Keys),
    msort(Keys, Sorted),
    format("~d~n", [Distinct]),
    length(Top, 10),
    append(Top, _, Sorted),
    forall(member(k(NC, W), Top), (C is -NC, format("~w ~d~n", [W, C]))).
