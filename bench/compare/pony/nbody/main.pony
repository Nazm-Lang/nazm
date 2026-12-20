use "format"

class Body
  var x: F64
  var y: F64
  var z: F64
  var vx: F64
  var vy: F64
  var vz: F64
  let mass: F64

  new create(x': F64, y': F64, z': F64, vx': F64, vy': F64, vz': F64, mass': F64) =>
    x = x'
    y = y'
    z = z'
    vx = vx'
    vy = vy'
    vz = vz'
    mass = mass'

primitive Sim
  fun pi(): F64 => 3.141592653589793
  fun solar_mass(): F64 => 4 * pi() * pi()
  fun days(): F64 => 365.24

  fun bodies(): Array[Body] =>
    let s = solar_mass()
    let d = days()
    [ Body(0, 0, 0, 0, 0, 0, s)
      Body(4.84143144246472090e+00, -1.16032004402742839e+00, -1.03622044471123109e-01,
        1.66007664274403694e-03 * d, 7.69901118419740425e-03 * d,
        -6.90460016972063023e-05 * d, 9.54791938424326609e-04 * s)
      Body(8.34336671824457987e+00, 4.12479856412430479e+00, -4.03523417114321381e-01,
        -2.76742510726862411e-03 * d, 4.99852801234917238e-03 * d,
        2.30417297573763929e-05 * d, 2.85885980666130812e-04 * s)
      Body(1.28943695621391310e+01, -1.51111514016986312e+01, -2.23307578892655734e-01,
        2.96460137564761618e-03 * d, 2.37847173959480950e-03 * d,
        -2.96589568540237556e-05 * d, 4.36624404335156298e-05 * s)
      Body(1.53796971148509165e+01, -2.59193146099879641e+01, 1.79258772950371181e-01,
        2.68067772490389322e-03 * d, 1.62824170038242295e-03 * d,
        -9.51592254519715870e-05 * d, 5.15138902046611451e-05 * s) ]

  fun offset_momentum(bodies': Array[Body]) ? =>
    var px: F64 = 0
    var py: F64 = 0
    var pz: F64 = 0
    for b in bodies'.values() do
      px = px + (b.vx * b.mass)
      py = py + (b.vy * b.mass)
      pz = pz + (b.vz * b.mass)
    end
    let sun = bodies'(0)?
    sun.vx = -px / solar_mass()
    sun.vy = -py / solar_mass()
    sun.vz = -pz / solar_mass()

  fun energy(bodies': Array[Body]): F64 ? =>
    var e: F64 = 0
    var i: USize = 0
    while i < 5 do
      let a = bodies'(i)?
      e = e + (0.5 * a.mass * ((a.vx * a.vx) + (a.vy * a.vy) + (a.vz * a.vz)))
      var j = i + 1
      while j < 5 do
        let b = bodies'(j)?
        let dx = a.x - b.x
        let dy = a.y - b.y
        let dz = a.z - b.z
        e = e - ((a.mass * b.mass) / ((dx * dx) + (dy * dy) + (dz * dz)).sqrt())
        j = j + 1
      end
      i = i + 1
    end
    e

  fun advance(bodies': Array[Body], dt: F64) ? =>
    var i: USize = 0
    while i < 5 do
      let a = bodies'(i)?
      var j = i + 1
      while j < 5 do
        let b = bodies'(j)?
        let dx = a.x - b.x
        let dy = a.y - b.y
        let dz = a.z - b.z
        let d2 = (dx * dx) + (dy * dy) + (dz * dz)
        let mag = dt / (d2 * d2.sqrt())
        a.vx = a.vx - (dx * b.mass * mag)
        a.vy = a.vy - (dy * b.mass * mag)
        a.vz = a.vz - (dz * b.mass * mag)
        b.vx = b.vx + (dx * a.mass * mag)
        b.vy = b.vy + (dy * a.mass * mag)
        b.vz = b.vz + (dz * a.mass * mag)
        j = j + 1
      end
      i = i + 1
    end
    for b in bodies'.values() do
      b.x = b.x + (dt * b.vx)
      b.y = b.y + (dt * b.vy)
      b.z = b.z + (dt * b.vz)
    end

actor Main
  fun show(e: F64): String =>
    Format.float[F64](e, FormatFix where prec = 9)

  new create(env: Env) =>
    let n: USize = try env.args(1)?.usize()? else 1000 end
    try
      let bodies = Sim.bodies()
      Sim.offset_momentum(bodies)?
      env.out.print(show(Sim.energy(bodies)?))
      var i: USize = 0
      while i < n do
        Sim.advance(bodies, 0.01)?
        i = i + 1
      end
      env.out.print(show(Sim.energy(bodies)?))
    end
