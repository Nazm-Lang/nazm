import System.Environment (getArgs)
import Text.Printf (printf)
import Data.Bits (shiftL)

data Tree = Leaf | Node !Tree !Tree

make :: Int -> Tree
make 0 = Leaf
make d = Node (make (d - 1)) (make (d - 1))

check :: Tree -> Int
check Leaf = 1
check (Node l r) = 1 + check l + check r

main :: IO ()
main = do
  args <- getArgs
  let minDepth = 4
      maxDepth = max (minDepth + 2) (case args of (s : _) -> read s; _ -> 10)
      stretch = maxDepth + 1
  printf "stretch tree of depth %d\t check: %d\n" stretch (check (make stretch))
  let longLived = make maxDepth
  longLived `seq` return ()
  mapM_ (\d -> do
           let iterations = 1 `shiftL` (maxDepth - d + minDepth) :: Int
               total = sumChecks d iterations 0
           total `seq` printf "%d\t trees of depth %d\t check: %d\n" iterations d total)
        [minDepth, minDepth + 2 .. maxDepth]
  printf "long lived tree of depth %d\t check: %d\n" maxDepth (check longLived)

sumChecks :: Int -> Int -> Int -> Int
sumChecks _ 0 acc = acc
sumChecks d i acc = let c = check (make d) in c `seq` sumChecks d (i - 1) (acc + c)
