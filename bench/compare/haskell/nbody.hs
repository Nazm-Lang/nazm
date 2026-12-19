import Control.Monad
import Control.Monad.ST
import Data.Array.Base (unsafeRead, unsafeWrite)
import Data.Array.ST
import System.Environment (getArgs)
import Text.Printf (printf)

solarMass, daysPerYear :: Double
solarMass = 4 * pi * pi
daysPerYear = 365.24

-- Body b occupies slots 7b .. 7b+6: x y z vx vy vz mass.
initial :: [Double]
initial =
  [ 0, 0, 0, 0, 0, 0, solarMass
  , 4.84143144246472090e+00, -1.16032004402742839e+00, -1.03622044471123109e-01
  , 1.66007664274403694e-03 * daysPerYear, 7.69901118419740425e-03 * daysPerYear
  , -6.90460016972063023e-05 * daysPerYear, 9.54791938424326609e-04 * solarMass
  , 8.34336671824457987e+00, 4.12479856412430479e+00, -4.03523417114321381e-01
  , -2.76742510726862411e-03 * daysPerYear, 4.99852801234917238e-03 * daysPerYear
  , 2.30417297573763929e-05 * daysPerYear, 2.85885980666130812e-04 * solarMass
  , 1.28943695621391310e+01, -1.51111514016986312e+01, -2.23307578892655734e-01
  , 2.96460137564761618e-03 * daysPerYear, 2.37847173959480950e-03 * daysPerYear
  , -2.96589568540237556e-05 * daysPerYear, 4.36624404335156298e-05 * solarMass
  , 1.53796971148509165e+01, -2.59193146099879641e+01, 1.79258772950371181e-01
  , 2.68067772490389322e-03 * daysPerYear, 1.62824170038242295e-03 * daysPerYear
  , -9.51592254519715870e-05 * daysPerYear, 5.15138902046611451e-05 * solarMass
  ]

type Bodies s = STUArray s Int Double

offsetMomentum :: Bodies s -> ST s ()
offsetMomentum a = do
  let sumv k = foldM (\acc i -> do v <- unsafeRead a (7 * i + k); m <- unsafeRead a (7 * i + 6)
                                   return (acc + v * m)) 0 [0 .. 4]
  px <- sumv 3
  py <- sumv 4
  pz <- sumv 5
  unsafeWrite a 3 (-px / solarMass)
  unsafeWrite a 4 (-py / solarMass)
  unsafeWrite a 5 (-pz / solarMass)

energy :: Bodies s -> ST s Double
energy a = foldM step 0 [0 .. 4]
  where
    step e i = do
      vx <- unsafeRead a (7 * i + 3); vy <- unsafeRead a (7 * i + 4); vz <- unsafeRead a (7 * i + 5)
      m <- unsafeRead a (7 * i + 6)
      let e1 = e + 0.5 * m * (vx * vx + vy * vy + vz * vz)
      foldM (inner i m) e1 [i + 1 .. 4]
    inner i m e j = do
      x1 <- unsafeRead a (7 * i); y1 <- unsafeRead a (7 * i + 1); z1 <- unsafeRead a (7 * i + 2)
      x2 <- unsafeRead a (7 * j); y2 <- unsafeRead a (7 * j + 1); z2 <- unsafeRead a (7 * j + 2)
      m2 <- unsafeRead a (7 * j + 6)
      let dx = x1 - x2; dy = y1 - y2; dz = z1 - z2
      return (e - m * m2 / sqrt (dx * dx + dy * dy + dz * dz))

advance :: Double -> Bodies s -> ST s ()
advance dt a = do
  forM_ [0 .. 4] $ \i ->
    forM_ [i + 1 .. 4] $ \j -> do
      x1 <- unsafeRead a (7 * i); y1 <- unsafeRead a (7 * i + 1); z1 <- unsafeRead a (7 * i + 2)
      x2 <- unsafeRead a (7 * j); y2 <- unsafeRead a (7 * j + 1); z2 <- unsafeRead a (7 * j + 2)
      m1 <- unsafeRead a (7 * i + 6); m2 <- unsafeRead a (7 * j + 6)
      let dx = x1 - x2; dy = y1 - y2; dz = z1 - z2
          d2 = dx * dx + dy * dy + dz * dz
          mag = dt / (d2 * sqrt d2)
      -- a->v -= d * mb * mag ; b->v += d * ma * mag
      ax <- unsafeRead a (7 * i + 3); ay <- unsafeRead a (7 * i + 4); az <- unsafeRead a (7 * i + 5)
      bx <- unsafeRead a (7 * j + 3); by <- unsafeRead a (7 * j + 4); bz <- unsafeRead a (7 * j + 5)
      unsafeWrite a (7 * i + 3) (ax - dx * m2 * mag)
      unsafeWrite a (7 * i + 4) (ay - dy * m2 * mag)
      unsafeWrite a (7 * i + 5) (az - dz * m2 * mag)
      unsafeWrite a (7 * j + 3) (bx + dx * m1 * mag)
      unsafeWrite a (7 * j + 4) (by + dy * m1 * mag)
      unsafeWrite a (7 * j + 5) (bz + dz * m1 * mag)
  forM_ [0 .. 4] $ \i ->
    forM_ [0 .. 2] $ \k -> do
      p <- unsafeRead a (7 * i + k)
      v <- unsafeRead a (7 * i + 3 + k)
      unsafeWrite a (7 * i + k) (p + dt * v)

main :: IO ()
main = do
  args <- getArgs
  let n = case args of (s : _) -> read s; _ -> 1000 :: Int
      (e0, e1) = runST $ do
        a <- newListArray (0, 34) initial
        offsetMomentum a
        before <- energy a
        replicateM_ n (advance 0.01 a)
        after <- energy a
        return (before, after)
  printf "%.9f\n" e0
  printf "%.9f\n" e1
