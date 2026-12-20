module Main

import Data.Maybe
import Data.String
import System

data Tree = Leaf | Node Tree Tree

make : Int -> Tree
make depth = if depth > 0 then Node (make (depth - 1)) (make (depth - 1)) else Node Leaf Leaf

check : Tree -> Int
check (Node Leaf _) = 1
check (Node l r) = 1 + check l + check r
check Leaf = 0

sumChecks : Int -> Int -> Int -> Int
sumChecks i d acc = if i <= 0 then acc else sumChecks (i - 1) d (acc + check (make d))

pow2 : Int -> Int
pow2 k = if k <= 0 then 1 else 2 * pow2 (k - 1)

depths : Int -> Int -> Int -> IO ()
depths d maxDepth minDepth =
  if d > maxDepth
    then pure ()
    else do
      let iterations : Int = pow2 (maxDepth - d + minDepth)
      putStrLn (show iterations ++ "\t trees of depth " ++ show d ++ "\t check: "
                ++ show (sumChecks iterations d 0))
      depths (d + 2) maxDepth minDepth

main : IO ()
main = do
  args <- getArgs
  let minDepth : Int = 4
  let arg : Int = case args of
                    (_ :: a :: _) => fromMaybe 10 (parsePositive a)
                    _ => 10
  let maxDepth = max arg (minDepth + 2)
  let stretch = maxDepth + 1
  putStrLn ("stretch tree of depth " ++ show stretch ++ "\t check: " ++ show (check (make stretch)))
  let longLived = make maxDepth
  depths minDepth maxDepth minDepth
  putStrLn ("long lived tree of depth " ++ show maxDepth ++ "\t check: " ++ show (check longLived))
