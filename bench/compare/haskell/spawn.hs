-- Concurrency: forkIO N threads (1,000,000 by default), each adding 1 to a shared atomic counter; the
-- thread that makes it N releases main, which prints the count. Built -threaded, run with -N (baked in).
import Control.Concurrent
import Control.Monad
import Data.IORef
import System.Environment

main :: IO ()
main = do
  args <- getArgs
  let n = case args of (a : _) -> read a; _ -> 1000000 :: Int
  counter <- newIORef (0 :: Int)
  done <- newEmptyMVar
  forM_ [1 .. n] $ \_ -> forkIO $ do
    c <- atomicModifyIORef' counter (\x -> (x + 1, x + 1))
    when (c == n) (putMVar done ())
  when (n > 0) (takeMVar done)
  readIORef counter >>= print
