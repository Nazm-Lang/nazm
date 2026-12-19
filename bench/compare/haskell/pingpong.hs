-- Concurrency: N round trips (100,000 by default) between two threads over two bounded queues of
-- capacity 1 (STM TBQueue); prints the sum of the values that came back.
import Control.Concurrent
import Control.Concurrent.STM
import Control.Monad
import System.Environment

main :: IO ()
main = do
  args <- getArgs
  let n = case args of (a : _) -> read a; _ -> 100000 :: Int
  ping <- newTBQueueIO 1
  pong <- newTBQueueIO 1
  out <- newEmptyMVar
  _ <- forkIO $ forM_ [1 .. n] $ \_ -> do
    v <- atomically (readTBQueue ping)
    atomically (writeTBQueue pong (v + 1 :: Int))
  _ <- forkIO $ do
    let loop i s
          | i >= n = putMVar out s
          | otherwise = do
              atomically (writeTBQueue ping i)
              v <- atomically (readTBQueue pong)
              loop (i + 1) (s + v)
    loop 0 0
  takeMVar out >>= print
