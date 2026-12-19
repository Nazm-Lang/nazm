module Main

import Data.List
import Data.Maybe
import Data.String
import System

record Body where
  constructor MkBody
  x, y, z, vx, vy, vz, mass : Double

pi' : Double
pi' = 3.141592653589793

solarMass : Double
solarMass = 4 * pi' * pi'

daysPerYear : Double
daysPerYear = 365.24

initial : List Body
initial =
  [ MkBody 0 0 0 0 0 0 solarMass
  , MkBody 4.84143144246472090e+00 (-1.16032004402742839e+00) (-1.03622044471123109e-01)
           (1.66007664274403694e-03 * daysPerYear) (7.69901118419740425e-03 * daysPerYear)
           (-6.90460016972063023e-05 * daysPerYear) (9.54791938424326609e-04 * solarMass)
  , MkBody 8.34336671824457987e+00 4.12479856412430479e+00 (-4.03523417114321381e-01)
           (-2.76742510726862411e-03 * daysPerYear) (4.99852801234917238e-03 * daysPerYear)
           (2.30417297573763929e-05 * daysPerYear) (2.85885980666130812e-04 * solarMass)
  , MkBody 1.28943695621391310e+01 (-1.51111514016986312e+01) (-2.23307578892655734e-01)
           (2.96460137564761618e-03 * daysPerYear) (2.37847173959480950e-03 * daysPerYear)
           (-2.96589568540237556e-05 * daysPerYear) (4.36624404335156298e-05 * solarMass)
  , MkBody 1.53796971148509165e+01 (-2.59193146099879641e+01) 1.79258772950371181e-01
           (2.68067772490389322e-03 * daysPerYear) (1.62824170038242295e-03 * daysPerYear)
           (-9.51592254519715870e-05 * daysPerYear) (5.15138902046611451e-05 * solarMass)
  ]

offsetMomentum : List Body -> List Body
offsetMomentum [] = []
offsetMomentum (sun :: rest) =
  let bs = sun :: rest
      px = foldl (\p, b => p + b.vx * b.mass) 0 bs
      py = foldl (\p, b => p + b.vy * b.mass) 0 bs
      pz = foldl (\p, b => p + b.vz * b.mass) 0 bs
  in ({ vx := -px / solarMass, vy := -py / solarMass, vz := -pz / solarMass } sun) :: rest

-- Potential energy of body a against every body after it.
pairs : Body -> List Body -> Double -> Double
pairs a [] e = e
pairs a (b :: bs) e =
  let dx = a.x - b.x
      dy = a.y - b.y
      dz = a.z - b.z
  in pairs a bs (e - a.mass * b.mass / sqrt (dx * dx + dy * dy + dz * dz))

energy : List Body -> Double -> Double
energy [] e = e
energy (a :: bs) e =
  energy bs (pairs a bs (e + 0.5 * a.mass * (a.vx * a.vx + a.vy * a.vy + a.vz * a.vz)))

-- Pull a against each later body in turn, as the C loop does; returns a and the updated later bodies.
pull : Double -> Body -> List Body -> (Body, List Body)
pull dt a [] = (a, [])
pull dt a (b :: bs) =
  let dx = a.x - b.x
      dy = a.y - b.y
      dz = a.z - b.z
      d2 = dx * dx + dy * dy + dz * dz
      mag = dt / (d2 * sqrt d2)
      a' = { vx := a.vx - dx * b.mass * mag, vy := a.vy - dy * b.mass * mag, vz := a.vz - dz * b.mass * mag } a
      b' = { vx := b.vx + dx * a.mass * mag, vy := b.vy + dy * a.mass * mag, vz := b.vz + dz * a.mass * mag } b
      (a'', bs') = pull dt a' bs
  in (a'', b' :: bs')

velocities : Double -> List Body -> List Body
velocities dt [] = []
velocities dt (a :: bs) =
  let (a', bs') = pull dt a bs
  in a' :: velocities dt bs'

move : Double -> Body -> Body
move dt b = { x := b.x + dt * b.vx, y := b.y + dt * b.vy, z := b.z + dt * b.vz } b

advance : Double -> List Body -> List Body
advance dt bs = map (move dt) (velocities dt bs)

run : Nat -> List Body -> List Body
run Z bs = bs
run (S k) bs = run k (advance 0.01 bs)

-- "%.9f": Idris has no printf, so scale, round and pad by hand.
fixed9 : Double -> String
fixed9 d =
  let neg = d < 0
      scaled : Integer = cast (floor (abs d * 1.0e9 + 0.5))
      ip = scaled `div` 1000000000
      fp = show (scaled `mod` 1000000000)
  in (if neg then "-" else "") ++ show ip ++ "." ++ replicate (minus 9 (length fp)) '0' ++ fp

main : IO ()
main = do
  args <- getArgs
  let n : Nat = case args of
                  (_ :: a :: _) => cast (fromMaybe 1000 (parsePositive {a = Integer} a))
                  _ => 1000
  let bs = offsetMomentum initial
  putStrLn (fixed9 (energy bs 0))
  putStrLn (fixed9 (energy (run n bs) 0))
