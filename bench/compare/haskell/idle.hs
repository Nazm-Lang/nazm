-- Concurrency: memory per live task -- N threads (100,000 by default) all blocked on one MVar at once;
-- main waits until every one has started, then fills the MVar (readMVar wakes them all) and they end.
import Control.Concurrent
import Control.Monad
import Data.IORef
import System.Environment

main :: IO ()
main = do
  args <- getArgs
  let n = case args of (a : _) -> read a; _ -> 100000 :: Int
  gate <- newEmptyMVar
  started <- newIORef (0 :: Int)
  finished <- newIORef (0 :: Int)
  done <- newEmptyMVar
  forM_ [1 .. n] $ \_ -> forkIO $ do
    atomicModifyIORef' started (\x -> (x + 1, ()))
    readMVar gate
    c <- atomicModifyIORef' finished (\x -> (x + 1, x + 1))
    when (c == n) (putMVar done ())
  let wait = do
        s <- readIORef started
        when (s < n) (threadDelay 1000 >> wait)
  wait
  putMVar gate ()
  when (n > 0) (takeMVar done)
  readIORef started >>= print
