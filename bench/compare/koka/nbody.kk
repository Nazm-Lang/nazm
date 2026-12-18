import std/os/env
import std/num/float64

val pi64 : float64 = 3.141592653589793
val solar-mass : float64 = 4.0 * pi64 * pi64
val days-per-year : float64 = 365.24

struct body
  x : float64
  y : float64
  z : float64
  vx : float64
  vy : float64
  vz : float64
  mass : float64

fun initial() : vector<body>
  [ Body(0.0, 0.0, 0.0, 0.0, 0.0, 0.0, solar-mass),
    Body(4.84143144246472090e+00, -1.16032004402742839e+00, -1.03622044471123109e-01,
         1.66007664274403694e-03 * days-per-year, 7.69901118419740425e-03 * days-per-year,
         -6.90460016972063023e-05 * days-per-year, 9.54791938424326609e-04 * solar-mass),
    Body(8.34336671824457987e+00, 4.12479856412430479e+00, -4.03523417114321381e-01,
         -2.76742510726862411e-03 * days-per-year, 4.99852801234917238e-03 * days-per-year,
         2.30417297573763929e-05 * days-per-year, 2.85885980666130812e-04 * solar-mass),
    Body(1.28943695621391310e+01, -1.51111514016986312e+01, -2.23307578892655734e-01,
         2.96460137564761618e-03 * days-per-year, 2.37847173959480950e-03 * days-per-year,
         -2.96589568540237556e-05 * days-per-year, 4.36624404335156298e-05 * solar-mass),
    Body(1.53796971148509165e+01, -2.59193146099879641e+01, 1.79258772950371181e-01,
         2.68067772490389322e-03 * days-per-year, 1.62824170038242295e-03 * days-per-year,
         -9.51592254519715870e-05 * days-per-year, 5.15138902046611451e-05 * solar-mass) ].vector

fun offset-momentum(bs : vector<body>) : vector<body>
  val bl = bs.list
  val px = bl.foldl(0.0, fn(p, b) p + b.vx * b.mass)
  val py = bl.foldl(0.0, fn(p, b) p + b.vy * b.mass)
  val pz = bl.foldl(0.0, fn(p, b) p + b.vz * b.mass)
  match bl
    Cons(sun, rest) ->
      Cons(sun(vx = 0.0 - px / solar-mass, vy = 0.0 - py / solar-mass, vz = 0.0 - pz / solar-mass), rest).vector
    Nil -> bs

fun energy(bs : vector<body>) : <div,exn> float64
  var e := 0.0
  for(5) fn(i)
    val a = bs[i]
    e := e + 0.5 * a.mass * (a.vx * a.vx + a.vy * a.vy + a.vz * a.vz)
    for-range(i + 1, 5) fn(j)
      val b = bs[j]
      val dx = a.x - b.x
      val dy = a.y - b.y
      val dz = a.z - b.z
      e := e - a.mass * b.mass / sqrt(dx * dx + dy * dy + dz * dz)
  e

fun for-range(lo : int, hi : int, action : int -> <div|e> ()) : <div|e> ()
  if lo < hi then
    action(lo)
    for-range(lo + 1, hi, action)

fun advance(bs0 : vector<body>, dt : float64) : <div,exn> vector<body>
  var bs := bs0
  for(5) fn(i)
    for-range(i + 1, 5) fn(j)
      val a = bs[i]
      val b = bs[j]
      val dx = a.x - b.x
      val dy = a.y - b.y
      val dz = a.z - b.z
      val d2 = dx * dx + dy * dy + dz * dz
      val mag = dt / (d2 * sqrt(d2))
      bs[i] := a(vx = a.vx - dx * b.mass * mag, vy = a.vy - dy * b.mass * mag, vz = a.vz - dz * b.mass * mag)
      bs[j] := b(vx = b.vx + dx * a.mass * mag, vy = b.vy + dy * a.mass * mag, vz = b.vz + dz * a.mass * mag)
  for(5) fn(i)
    val b = bs[i]
    bs[i] := b(x = b.x + dt * b.vx, y = b.y + dt * b.vy, z = b.z + dt * b.vz)
  bs

fun run(bs : vector<body>, n : int) : <div,exn> vector<body>
  if n <= 0 then bs else run(advance(bs, 0.01), n - 1)

fun main()
  val n = match get-argv().tail
    Cons(a, _) -> a.parse-int.default(1000)
    Nil -> 1000
  val bs = offset-momentum(initial())
  println(energy(bs).show-fixed(9))
  println(energy(run(bs, n)).show-fixed(9))
