defmodule NBody do
  @pi 3.141592653589793
  @solar_mass 4 * @pi * @pi
  @days 365.24

  # A body is {x, y, z, vx, vy, vz, mass}.
  def bodies do
    [
      {0.0, 0.0, 0.0, 0.0, 0.0, 0.0, @solar_mass},
      {4.84143144246472090e+00, -1.16032004402742839e+00, -1.03622044471123109e-01,
       1.66007664274403694e-03 * @days, 7.69901118419740425e-03 * @days,
       -6.90460016972063023e-05 * @days, 9.54791938424326609e-04 * @solar_mass},
      {8.34336671824457987e+00, 4.12479856412430479e+00, -4.03523417114321381e-01,
       -2.76742510726862411e-03 * @days, 4.99852801234917238e-03 * @days,
       2.30417297573763929e-05 * @days, 2.85885980666130812e-04 * @solar_mass},
      {1.28943695621391310e+01, -1.51111514016986312e+01, -2.23307578892655734e-01,
       2.96460137564761618e-03 * @days, 2.37847173959480950e-03 * @days,
       -2.96589568540237556e-05 * @days, 4.36624404335156298e-05 * @solar_mass},
      {1.53796971148509165e+01, -2.59193146099879641e+01, 1.79258772950371181e-01,
       2.68067772490389322e-03 * @days, 1.62824170038242295e-03 * @days,
       -9.51592254519715870e-05 * @days, 5.15138902046611451e-05 * @solar_mass}
    ]
  end

  def offset_momentum([{x, y, z, _, _, _, m} | rest] = bs) do
    {px, py, pz} =
      Enum.reduce(bs, {0.0, 0.0, 0.0}, fn {_, _, _, vx, vy, vz, mass}, {ax, ay, az} ->
        {ax + vx * mass, ay + vy * mass, az + vz * mass}
      end)

    [{x, y, z, -px / @solar_mass, -py / @solar_mass, -pz / @solar_mass, m} | rest]
  end

  def energy([]), do: 0.0

  def energy([{x, y, z, vx, vy, vz, m} | rest]) do
    kinetic = 0.5 * m * (vx * vx + vy * vy + vz * vz)

    potential =
      Enum.reduce(rest, 0.0, fn {x2, y2, z2, _, _, _, m2}, e ->
        dx = x - x2
        dy = y - y2
        dz = z - z2
        e - m * m2 / :math.sqrt(dx * dx + dy * dy + dz * dz)
      end)

    kinetic + potential + energy(rest)
  end

  # Each body against every later one, in the order of the C program.
  def velocities([], _), do: []

  def velocities([a | rest], dt) do
    {a1, rest1} = interact(a, rest, dt, [])
    [a1 | velocities(rest1, dt)]
  end

  defp interact(a, [], _, acc), do: {a, Enum.reverse(acc)}

  defp interact({x, y, z, vx, vy, vz, m}, [{x2, y2, z2, vx2, vy2, vz2, m2} | t], dt, acc) do
    dx = x - x2
    dy = y - y2
    dz = z - z2
    d2 = dx * dx + dy * dy + dz * dz
    mag = dt / (d2 * :math.sqrt(d2))
    a1 = {x, y, z, vx - dx * m2 * mag, vy - dy * m2 * mag, vz - dz * m2 * mag, m}
    b1 = {x2, y2, z2, vx2 + dx * m * mag, vy2 + dy * m * mag, vz2 + dz * m * mag, m2}
    interact(a1, t, dt, [b1 | acc])
  end

  def advance(bs, dt) do
    for {x, y, z, vx, vy, vz, m} <- velocities(bs, dt) do
      {x + dt * vx, y + dt * vy, z + dt * vz, vx, vy, vz, m}
    end
  end

  def run(0, bs), do: bs
  def run(n, bs), do: run(n - 1, advance(bs, 0.01))

  def fmt(f), do: :erlang.float_to_binary(f, decimals: 9)
end

defmodule Bench do
  def main(argv) do
    n =
      case argv do
        [s] -> String.to_integer(s)
        _ -> 1000
      end

    bs = NBody.offset_momentum(NBody.bodies())
    IO.puts(NBody.fmt(NBody.energy(bs)))
    IO.puts(NBody.fmt(NBody.energy(NBody.run(n, bs))))
  end
end
