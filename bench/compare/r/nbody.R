SOLAR_MASS <- 4 * pi * pi
DAYS_PER_YEAR <- 365.24

# Columns: x y z vx vy vz mass, one row per body.
bodies <- matrix(c(
  0, 0, 0, 0, 0, 0, SOLAR_MASS,
  4.84143144246472090e+00, -1.16032004402742839e+00, -1.03622044471123109e-01,
  1.66007664274403694e-03 * DAYS_PER_YEAR, 7.69901118419740425e-03 * DAYS_PER_YEAR,
  -6.90460016972063023e-05 * DAYS_PER_YEAR, 9.54791938424326609e-04 * SOLAR_MASS,
  8.34336671824457987e+00, 4.12479856412430479e+00, -4.03523417114321381e-01,
  -2.76742510726862411e-03 * DAYS_PER_YEAR, 4.99852801234917238e-03 * DAYS_PER_YEAR,
  2.30417297573763929e-05 * DAYS_PER_YEAR, 2.85885980666130812e-04 * SOLAR_MASS,
  1.28943695621391310e+01, -1.51111514016986312e+01, -2.23307578892655734e-01,
  2.96460137564761618e-03 * DAYS_PER_YEAR, 2.37847173959480950e-03 * DAYS_PER_YEAR,
  -2.96589568540237556e-05 * DAYS_PER_YEAR, 4.36624404335156298e-05 * SOLAR_MASS,
  1.53796971148509165e+01, -2.59193146099879641e+01, 1.79258772950371181e-01,
  2.68067772490389322e-03 * DAYS_PER_YEAR, 1.62824170038242295e-03 * DAYS_PER_YEAR,
  -9.51592254519715870e-05 * DAYS_PER_YEAR, 5.15138902046611451e-05 * SOLAR_MASS
), nrow = 5, byrow = TRUE)

offset_momentum <- function(b) {
  b[1, 4:6] <- -colSums(b[, 4:6] * b[, 7]) / SOLAR_MASS
  b
}

energy <- function(b) {
  e <- 0
  for (i in 1:5) {
    e <- e + 0.5 * b[i, 7] * (b[i, 4] * b[i, 4] + b[i, 5] * b[i, 5] + b[i, 6] * b[i, 6])
    if (i < 5) for (j in (i + 1):5) {
      dx <- b[i, 1] - b[j, 1]
      dy <- b[i, 2] - b[j, 2]
      dz <- b[i, 3] - b[j, 3]
      e <- e - b[i, 7] * b[j, 7] / sqrt(dx * dx + dy * dy + dz * dz)
    }
  }
  e
}

advance <- function(b, dt) {
  for (i in 1:4) {
    for (j in (i + 1):5) {
      dx <- b[i, 1] - b[j, 1]
      dy <- b[i, 2] - b[j, 2]
      dz <- b[i, 3] - b[j, 3]
      d2 <- dx * dx + dy * dy + dz * dz
      mag <- dt / (d2 * sqrt(d2))
      b[i, 4] <- b[i, 4] - dx * b[j, 7] * mag
      b[i, 5] <- b[i, 5] - dy * b[j, 7] * mag
      b[i, 6] <- b[i, 6] - dz * b[j, 7] * mag
      b[j, 4] <- b[j, 4] + dx * b[i, 7] * mag
      b[j, 5] <- b[j, 5] + dy * b[i, 7] * mag
      b[j, 6] <- b[j, 6] + dz * b[i, 7] * mag
    }
  }
  b[, 1:3] <- b[, 1:3] + dt * b[, 4:6]
  b
}

args <- commandArgs(trailingOnly = TRUE)
n <- if (length(args) > 0) as.integer(args[1]) else 1000L
bodies <- offset_momentum(bodies)
cat(sprintf("%.9f\n", energy(bodies)))
for (k in seq_len(n)) bodies <- advance(bodies, 0.01)
cat(sprintf("%.9f\n", energy(bodies)))
