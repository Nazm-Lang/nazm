import gleam/int
import gleam/io
import gleam/list

@external(erlang, "bench_ffi", "args")
fn args() -> List(String)

@external(erlang, "bench_ffi", "fmt9")
fn fmt9(f: Float) -> String

@external(erlang, "math", "sqrt")
fn sqrt(x: Float) -> Float

const solar_mass = 39.47841760435743

const days = 365.24

type Body {
  Body(x: Float, y: Float, z: Float, vx: Float, vy: Float, vz: Float, m: Float)
}

fn bodies() -> List(Body) {
  [
    Body(0.0, 0.0, 0.0, 0.0, 0.0, 0.0, solar_mass),
    Body(
      4.8414314424647209e0,
      -1.16032004402742839e0,
      -1.03622044471123109e-01,
      1.66007664274403694e-03 *. days,
      7.69901118419740425e-03 *. days,
      -6.90460016972063023e-05 *. days,
      9.54791938424326609e-04 *. solar_mass,
    ),
    Body(
      8.34336671824457987e0,
      4.12479856412430479e0,
      -4.03523417114321381e-01,
      -2.76742510726862411e-03 *. days,
      4.99852801234917238e-03 *. days,
      2.30417297573763929e-05 *. days,
      2.85885980666130812e-04 *. solar_mass,
    ),
    Body(
      1.2894369562139131e1,
      -1.51111514016986312e1,
      -2.23307578892655734e-01,
      2.96460137564761618e-03 *. days,
      2.3784717395948095e-03 *. days,
      -2.96589568540237556e-05 *. days,
      4.36624404335156298e-05 *. solar_mass,
    ),
    Body(
      1.53796971148509165e1,
      -2.59193146099879641e1,
      1.79258772950371181e-01,
      2.68067772490389322e-03 *. days,
      1.62824170038242295e-03 *. days,
      -9.5159225451971587e-05 *. days,
      5.15138902046611451e-05 *. solar_mass,
    ),
  ]
}

fn offset_momentum(bs: List(Body)) -> List(Body) {
  let #(px, py, pz) =
    list.fold(bs, #(0.0, 0.0, 0.0), fn(acc, b) {
      #(acc.0 +. b.vx *. b.m, acc.1 +. b.vy *. b.m, acc.2 +. b.vz *. b.m)
    })
  case bs {
    [sun, ..rest] -> [
      Body(
        ..sun,
        vx: 0.0 -. px /. solar_mass,
        vy: 0.0 -. py /. solar_mass,
        vz: 0.0 -. pz /. solar_mass,
      ),
      ..rest
    ]
    [] -> []
  }
}

fn energy(bs: List(Body)) -> Float {
  case bs {
    [] -> 0.0
    [a, ..rest] -> {
      let kinetic =
        0.5 *. a.m *. { a.vx *. a.vx +. a.vy *. a.vy +. a.vz *. a.vz }
      let potential =
        list.fold(rest, 0.0, fn(e, b) {
          let dx = a.x -. b.x
          let dy = a.y -. b.y
          let dz = a.z -. b.z
          e -. a.m *. b.m /. sqrt(dx *. dx +. dy *. dy +. dz *. dz)
        })
      kinetic +. potential +. energy(rest)
    }
  }
}

// Each body against every later one, in the order of the C program.
fn velocities(bs: List(Body), dt: Float) -> List(Body) {
  case bs {
    [] -> []
    [a, ..rest] -> {
      let #(a1, rest1) = interact(a, rest, dt, [])
      [a1, ..velocities(rest1, dt)]
    }
  }
}

fn interact(
  a: Body,
  rest: List(Body),
  dt: Float,
  acc: List(Body),
) -> #(Body, List(Body)) {
  case rest {
    [] -> #(a, list.reverse(acc))
    [b, ..t] -> {
      let dx = a.x -. b.x
      let dy = a.y -. b.y
      let dz = a.z -. b.z
      let d2 = dx *. dx +. dy *. dy +. dz *. dz
      let mag = dt /. { d2 *. sqrt(d2) }
      let a1 =
        Body(
          ..a,
          vx: a.vx -. dx *. b.m *. mag,
          vy: a.vy -. dy *. b.m *. mag,
          vz: a.vz -. dz *. b.m *. mag,
        )
      let b1 =
        Body(
          ..b,
          vx: b.vx +. dx *. a.m *. mag,
          vy: b.vy +. dy *. a.m *. mag,
          vz: b.vz +. dz *. a.m *. mag,
        )
      interact(a1, t, dt, [b1, ..acc])
    }
  }
}

fn advance(bs: List(Body), dt: Float) -> List(Body) {
  list.map(velocities(bs, dt), fn(b) {
    Body(..b, x: b.x +. dt *. b.vx, y: b.y +. dt *. b.vy, z: b.z +. dt *. b.vz)
  })
}

fn run(n: Int, bs: List(Body)) -> List(Body) {
  case n {
    0 -> bs
    _ -> run(n - 1, advance(bs, 0.01))
  }
}

pub fn main() {
  let n = case args() {
    [s] -> {
      let assert Ok(n) = int.parse(s)
      n
    }
    _ -> 1000
  }
  let bs = offset_momentum(bodies())
  io.println(fmt9(energy(bs)))
  io.println(fmt9(energy(run(n, bs))))
}
