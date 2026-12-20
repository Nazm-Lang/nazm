-module(nbody).
-export([main/1]).

-define(PI, 3.141592653589793).
-define(SOLAR_MASS, (4 * ?PI * ?PI)).
-define(DAYS, 365.24).

%% A body is {X, Y, Z, VX, VY, VZ, Mass}.
bodies() ->
    [{0.0, 0.0, 0.0, 0.0, 0.0, 0.0, ?SOLAR_MASS},
     {4.84143144246472090e+00, -1.16032004402742839e+00, -1.03622044471123109e-01,
      1.66007664274403694e-03 * ?DAYS, 7.69901118419740425e-03 * ?DAYS,
      -6.90460016972063023e-05 * ?DAYS, 9.54791938424326609e-04 * ?SOLAR_MASS},
     {8.34336671824457987e+00, 4.12479856412430479e+00, -4.03523417114321381e-01,
      -2.76742510726862411e-03 * ?DAYS, 4.99852801234917238e-03 * ?DAYS,
      2.30417297573763929e-05 * ?DAYS, 2.85885980666130812e-04 * ?SOLAR_MASS},
     {1.28943695621391310e+01, -1.51111514016986312e+01, -2.23307578892655734e-01,
      2.96460137564761618e-03 * ?DAYS, 2.37847173959480950e-03 * ?DAYS,
      -2.96589568540237556e-05 * ?DAYS, 4.36624404335156298e-05 * ?SOLAR_MASS},
     {1.53796971148509165e+01, -2.59193146099879641e+01, 1.79258772950371181e-01,
      2.68067772490389322e-03 * ?DAYS, 1.62824170038242295e-03 * ?DAYS,
      -9.51592254519715870e-05 * ?DAYS, 5.15138902046611451e-05 * ?SOLAR_MASS}].

offset_momentum([{X, Y, Z, _, _, _, M} | Rest] = Bs) ->
    {PX, PY, PZ} = lists:foldl(
        fun({_, _, _, VX, VY, VZ, Mass}, {AX, AY, AZ}) ->
            {AX + VX * Mass, AY + VY * Mass, AZ + VZ * Mass}
        end, {0.0, 0.0, 0.0}, Bs),
    [{X, Y, Z, -PX / ?SOLAR_MASS, -PY / ?SOLAR_MASS, -PZ / ?SOLAR_MASS, M} | Rest].

energy([]) -> 0.0;
energy([{X, Y, Z, VX, VY, VZ, M} | Rest]) ->
    Kinetic = 0.5 * M * (VX * VX + VY * VY + VZ * VZ),
    Potential = lists:foldl(
        fun({X2, Y2, Z2, _, _, _, M2}, E) ->
            DX = X - X2, DY = Y - Y2, DZ = Z - Z2,
            E - M * M2 / math:sqrt(DX * DX + DY * DY + DZ * DZ)
        end, 0.0, Rest),
    Kinetic + Potential + energy(Rest).

%% Velocity update: each body against every later one, in the order of the C program.
velocities([], _) -> [];
velocities([A | Rest], Dt) ->
    {A1, Rest1} = interact(A, Rest, Dt, []),
    [A1 | velocities(Rest1, Dt)].

interact(A, [], _, Acc) -> {A, lists:reverse(Acc)};
interact({X, Y, Z, VX, VY, VZ, M}, [{X2, Y2, Z2, VX2, VY2, VZ2, M2} | T], Dt, Acc) ->
    DX = X - X2, DY = Y - Y2, DZ = Z - Z2,
    D2 = DX * DX + DY * DY + DZ * DZ,
    Mag = Dt / (D2 * math:sqrt(D2)),
    A1 = {X, Y, Z, VX - DX * M2 * Mag, VY - DY * M2 * Mag, VZ - DZ * M2 * Mag, M},
    B1 = {X2, Y2, Z2, VX2 + DX * M * Mag, VY2 + DY * M * Mag, VZ2 + DZ * M * Mag, M2},
    interact(A1, T, Dt, [B1 | Acc]).

advance(Bs, Dt) ->
    [{X + Dt * VX, Y + Dt * VY, Z + Dt * VZ, VX, VY, VZ, M}
     || {X, Y, Z, VX, VY, VZ, M} <- velocities(Bs, Dt)].

run(0, Bs) -> Bs;
run(N, Bs) -> run(N - 1, advance(Bs, 0.01)).

main(Args) ->
    N = case Args of [S] -> list_to_integer(S); _ -> 1000 end,
    Bs = offset_momentum(bodies()),
    io:format("~.9f~n", [energy(Bs)]),
    io:format("~.9f~n", [energy(run(N, Bs))]),
    halt(0).
