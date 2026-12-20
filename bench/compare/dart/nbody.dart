import 'dart:math';

const pi = 3.141592653589793;
const solarMass = 4 * pi * pi;
const daysPerYear = 365.24;

class Body {
  double x, y, z, vx, vy, vz;
  final double mass;
  Body(this.x, this.y, this.z, this.vx, this.vy, this.vz, this.mass);
}

final bodies = <Body>[
  Body(0, 0, 0, 0, 0, 0, solarMass),
  Body(4.84143144246472090e+00, -1.16032004402742839e+00, -1.03622044471123109e-01,
      1.66007664274403694e-03 * daysPerYear, 7.69901118419740425e-03 * daysPerYear,
      -6.90460016972063023e-05 * daysPerYear, 9.54791938424326609e-04 * solarMass),
  Body(8.34336671824457987e+00, 4.12479856412430479e+00, -4.03523417114321381e-01,
      -2.76742510726862411e-03 * daysPerYear, 4.99852801234917238e-03 * daysPerYear,
      2.30417297573763929e-05 * daysPerYear, 2.85885980666130812e-04 * solarMass),
  Body(1.28943695621391310e+01, -1.51111514016986312e+01, -2.23307578892655734e-01,
      2.96460137564761618e-03 * daysPerYear, 2.37847173959480950e-03 * daysPerYear,
      -2.96589568540237556e-05 * daysPerYear, 4.36624404335156298e-05 * solarMass),
  Body(1.53796971148509165e+01, -2.59193146099879641e+01, 1.79258772950371181e-01,
      2.68067772490389322e-03 * daysPerYear, 1.62824170038242295e-03 * daysPerYear,
      -9.51592254519715870e-05 * daysPerYear, 5.15138902046611451e-05 * solarMass),
];

void offsetMomentum() {
  double px = 0, py = 0, pz = 0;
  for (final b in bodies) {
    px += b.vx * b.mass;
    py += b.vy * b.mass;
    pz += b.vz * b.mass;
  }
  bodies[0].vx = -px / solarMass;
  bodies[0].vy = -py / solarMass;
  bodies[0].vz = -pz / solarMass;
}

double energy() {
  double e = 0;
  for (var i = 0; i < bodies.length; i++) {
    final a = bodies[i];
    e += 0.5 * a.mass * (a.vx * a.vx + a.vy * a.vy + a.vz * a.vz);
    for (var j = i + 1; j < bodies.length; j++) {
      final b = bodies[j];
      final dx = a.x - b.x, dy = a.y - b.y, dz = a.z - b.z;
      e -= a.mass * b.mass / sqrt(dx * dx + dy * dy + dz * dz);
    }
  }
  return e;
}

void advance(double dt) {
  for (var i = 0; i < bodies.length; i++) {
    final a = bodies[i];
    for (var j = i + 1; j < bodies.length; j++) {
      final b = bodies[j];
      final dx = a.x - b.x, dy = a.y - b.y, dz = a.z - b.z;
      final d2 = dx * dx + dy * dy + dz * dz;
      final mag = dt / (d2 * sqrt(d2));
      a.vx -= dx * b.mass * mag;
      a.vy -= dy * b.mass * mag;
      a.vz -= dz * b.mass * mag;
      b.vx += dx * a.mass * mag;
      b.vy += dy * a.mass * mag;
      b.vz += dz * a.mass * mag;
    }
  }
  for (final b in bodies) {
    b.x += dt * b.vx;
    b.y += dt * b.vy;
    b.z += dt * b.vz;
  }
}

void main(List<String> args) {
  final n = args.isNotEmpty ? int.parse(args[0]) : 1000;
  offsetMomentum();
  print(energy().toStringAsFixed(9));
  for (var i = 0; i < n; i++) {
    advance(0.01);
  }
  print(energy().toStringAsFixed(9));
}
