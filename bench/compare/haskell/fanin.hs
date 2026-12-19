-- Concurrency: P producers (8 by default) each send 1,000,000 / P integers into one bounded queue of
-- capacity 1,024 (STM TBQueue); main sums them and prints the sum.
import Control.Concurrent
import Control.Concurrent.STM
import Control.Monad
import System.Environment

main :: IO ()
main = do
  args <- getArgs
  let producers = case args of (a : _) -> read a; _ -> 8 :: Int
      each = 1000000 `div` producers
  q <- newTBQueueIO 1024
  forM_ [0 .. producers - 1] $ \p -> forkIO $
    forM_ [p * each .. p * each + each - 1] $ \i -> atomically (writeTBQueue q i)
  let loop :: Int -> Int -> IO Int
      loop 0 s = return s
      loop k s = do
        v <- atomically (readTBQueue q)
        let s' = s + v
        s' `seq` loop (k - 1) s'
  loop (producers * each) 0 >>= print
