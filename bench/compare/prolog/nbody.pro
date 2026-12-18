:- initialization(main, main).

solar_mass(M) :- M is 4 * pi * pi.

% b(X, Y, Z, VX, VY, VZ, Mass)
bodies([ b(0.0, 0.0, 0.0, 0.0, 0.0, 0.0, SM),
         b(4.84143144246472090e+00, -1.16032004402742839e+00, -1.03622044471123109e-01,
           VX1, VY1, VZ1, M1),
         b(8.34336671824457987e+00, 4.12479856412430479e+00, -4.03523417114321381e-01,
           VX2, VY2, VZ2, M2),
         b(1.28943695621391310e+01, -1.51111514016986312e+01, -2.23307578892655734e-01,
           VX3, VY3, VZ3, M3),
         b(1.53796971148509165e+01, -2.59193146099879641e+01, 1.79258772950371181e-01,
           VX4, VY4, VZ4, M4) ]) :-
    solar_mass(SM), D = 365.24,
    VX1 is 1.66007664274403694e-03 * D, VY1 is 7.69901118419740425e-03 * D,
    VZ1 is -6.90460016972063023e-05 * D, M1 is 9.54791938424326609e-04 * SM,
    VX2 is -2.76742510726862411e-03 * D, VY2 is 4.99852801234917238e-03 * D,
    VZ2 is 2.30417297573763929e-05 * D, M2 is 2.85885980666130812e-04 * SM,
    VX3 is 2.96460137564761618e-03 * D, VY3 is 2.37847173959480950e-03 * D,
    VZ3 is -2.96589568540237556e-05 * D, M3 is 4.36624404335156298e-05 * SM,
    VX4 is 2.68067772490389322e-03 * D, VY4 is 1.62824170038242295e-03 * D,
    VZ4 is -9.51592254519715870e-05 * D, M4 is 5.15138902046611451e-05 * SM.

offset_momentum([b(X, Y, Z, _, _, _, M)|Bs], [b(X, Y, Z, VX, VY, VZ, M)|Bs]) :-
    solar_mass(SM),
    momentum([b(X, Y, Z, 0.0, 0.0, 0.0, M)|Bs], 0.0, 0.0, 0.0, PX, PY, PZ),
    VX is -PX / SM, VY is -PY / SM, VZ is -PZ / SM.

momentum([], PX, PY, PZ, PX, PY, PZ).
momentum([b(_, _, _, VX, VY, VZ, M)|Bs], PX0, PY0, PZ0, PX, PY, PZ) :-
    PX1 is PX0 + VX * M, PY1 is PY0 + VY * M, PZ1 is PZ0 + VZ * M,
    momentum(Bs, PX1, PY1, PZ1, PX, PY, PZ).

energy(Bs, E) :- energy(Bs, 0.0, E).

energy([], E, E).
energy([b(X, Y, Z, VX, VY, VZ, M)|Bs], E0, E) :-
    E1 is E0 + 0.5 * M * (VX * VX + VY * VY + VZ * VZ),
    pair_energy(Bs, X, Y, Z, M, E1, E2),
    energy(Bs, E2, E).

pair_energy([], _, _, _, _, E, E).
pair_energy([b(X2, Y2, Z2, _, _, _, M2)|Bs], X, Y, Z, M, E0, E) :-
    DX is X - X2, DY is Y - Y2, DZ is Z - Z2,
    E1 is E0 - M * M2 / sqrt(DX * DX + DY * DY + DZ * DZ),
    pair_energy(Bs, X, Y, Z, M, E1, E).

% velocities: body i against every later body, in the order of the C loops
velocities([], _, []).
velocities([b(X, Y, Z, VX, VY, VZ, M)|Bs], DT, [b(X, Y, Z, VX1, VY1, VZ1, M)|Bs2]) :-
    pairs(Bs, X, Y, Z, M, DT, VX, VY, VZ, VX1, VY1, VZ1, Bs1),
    velocities(Bs1, DT, Bs2).

pairs([], _, _, _, _, _, VX, VY, VZ, VX, VY, VZ, []).
pairs([b(X2, Y2, Z2, VX2, VY2, VZ2, M2)|Bs], X, Y, Z, M, DT, VX0, VY0, VZ0, VX, VY, VZ,
      [b(X2, Y2, Z2, VX2n, VY2n, VZ2n, M2)|Bs1]) :-
    DX is X - X2, DY is Y - Y2, DZ is Z - Z2,
    D2 is DX * DX + DY * DY + DZ * DZ,
    Mag is DT / (D2 * sqrt(D2)),
    VX1 is VX0 - DX * M2 * Mag, VY1 is VY0 - DY * M2 * Mag, VZ1 is VZ0 - DZ * M2 * Mag,
    VX2n is VX2 + DX * M * Mag, VY2n is VY2 + DY * M * Mag, VZ2n is VZ2 + DZ * M * Mag,
    pairs(Bs, X, Y, Z, M, DT, VX1, VY1, VZ1, VX, VY, VZ, Bs1).

positions([], _, []).
positions([b(X, Y, Z, VX, VY, VZ, M)|Bs], DT, [b(X1, Y1, Z1, VX, VY, VZ, M)|Bs1]) :-
    X1 is X + DT * VX, Y1 is Y + DT * VY, Z1 is Z + DT * VZ,
    positions(Bs, DT, Bs1).

advance(Bs0, Bs) :- velocities(Bs0, 0.01, Bs1), positions(Bs1, 0.01, Bs).

run(0, Bs, Bs) :- !.
run(N, Bs0, Bs) :- advance(Bs0, Bs1), N1 is N - 1, run(N1, Bs1, Bs).

main :-
    current_prolog_flag(argv, Argv),
    (   Argv = [A|_] -> atom_number(A, N) ; N = 1000 ),
    bodies(Bs0), offset_momentum(Bs0, Bs1),
    energy(Bs1, E0), format("~9f~n", [E0]),
    run(N, Bs1, Bs2),
    energy(Bs2, E1), format("~9f~n", [E1]).
