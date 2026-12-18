import os
import math

const pi = 3.141592653589793
const solar_mass = 4.0 * pi * pi
const days_per_year = 365.24

struct Body {
mut:
	x    f64
	y    f64
	z    f64
	vx   f64
	vy   f64
	vz   f64
	mass f64
}

fn offset_momentum(mut bodies []Body) {
	mut px := 0.0
	mut py := 0.0
	mut pz := 0.0
	for b in bodies {
		px += b.vx * b.mass
		py += b.vy * b.mass
		pz += b.vz * b.mass
	}
	bodies[0].vx = -px / solar_mass
	bodies[0].vy = -py / solar_mass
	bodies[0].vz = -pz / solar_mass
}

fn energy(bodies []Body) f64 {
	mut e := 0.0
	for i in 0 .. 5 {
		a := bodies[i]
		e += 0.5 * a.mass * (a.vx * a.vx + a.vy * a.vy + a.vz * a.vz)
		for j in i + 1 .. 5 {
			b := bodies[j]
			dx := a.x - b.x
			dy := a.y - b.y
			dz := a.z - b.z
			e -= a.mass * b.mass / math.sqrt(dx * dx + dy * dy + dz * dz)
		}
	}
	return e
}

fn advance(mut bodies []Body, dt f64) {
	for i in 0 .. 5 {
		for j in i + 1 .. 5 {
			dx := bodies[i].x - bodies[j].x
			dy := bodies[i].y - bodies[j].y
			dz := bodies[i].z - bodies[j].z
			d2 := dx * dx + dy * dy + dz * dz
			mag := dt / (d2 * math.sqrt(d2))
			bodies[i].vx -= dx * bodies[j].mass * mag
			bodies[i].vy -= dy * bodies[j].mass * mag
			bodies[i].vz -= dz * bodies[j].mass * mag
			bodies[j].vx += dx * bodies[i].mass * mag
			bodies[j].vy += dy * bodies[i].mass * mag
			bodies[j].vz += dz * bodies[i].mass * mag
		}
	}
	for i in 0 .. 5 {
		bodies[i].x += dt * bodies[i].vx
		bodies[i].y += dt * bodies[i].vy
		bodies[i].z += dt * bodies[i].vz
	}
}

fn main() {
	n := if os.args.len > 1 { os.args[1].int() } else { 1000 }
	mut bodies := [
		Body{0, 0, 0, 0, 0, 0, solar_mass},
		Body{4.84143144246472090e+00, -1.16032004402742839e+00, -1.03622044471123109e-01, 1.66007664274403694e-03 * days_per_year, 7.69901118419740425e-03 * days_per_year, -6.90460016972063023e-05 * days_per_year, 9.54791938424326609e-04 * solar_mass},
		Body{8.34336671824457987e+00, 4.12479856412430479e+00, -4.03523417114321381e-01, -2.76742510726862411e-03 * days_per_year, 4.99852801234917238e-03 * days_per_year, 2.30417297573763929e-05 * days_per_year, 2.85885980666130812e-04 * solar_mass},
		Body{1.28943695621391310e+01, -1.51111514016986312e+01, -2.23307578892655734e-01, 2.96460137564761618e-03 * days_per_year, 2.37847173959480950e-03 * days_per_year, -2.96589568540237556e-05 * days_per_year, 4.36624404335156298e-05 * solar_mass},
		Body{1.53796971148509165e+01, -2.59193146099879641e+01, 1.79258772950371181e-01, 2.68067772490389322e-03 * days_per_year, 1.62824170038242295e-03 * days_per_year, -9.51592254519715870e-05 * days_per_year, 5.15138902046611451e-05 * solar_mass},
	]
	offset_momentum(mut bodies)
	println('${energy(bodies):.9f}')
	for _ in 0 .. n {
		advance(mut bodies, 0.01)
	}
	println('${energy(bodies):.9f}')
}
