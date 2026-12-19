-- Concurrency: the parallel CPU job -- W workers (forkIO, -N capabilities) count the primes below
-- 3,000,000 in blocks of 1,000; block b is worker (b mod W)'s.
{-# LANGUAGE BangPatterns #-}
import Control.Concurrent
import Control.Monad
import System.Environment

isPrime :: Int -> Bool
isPrime n
  | n < 2 = False
  | even n = n == 2
  | otherwise = go 3
  where
    go !d
      | d * d > n = True
      | n `rem` d == 0 = False
      | otherwise = go (d + 2)

countBlock :: Int -> Int
countBlock b = go (b * 1000) 0
  where
    end = b * 1000 + 1000
    go !n !f
      | n >= end = f
      | isPrime n = go (n + 1) (f + 1)
      | otherwise = go (n + 1) f

countW :: Int -> Int -> Int
countW w workers = go w 0
  where
    go !b !f
      | b >= 3000 = f
      | otherwise = go (b + workers) (f + countBlock b)

main :: IO ()
main = do
  args <- getArgs
  let workers = case args of (a : _) -> read a; _ -> 1 :: Int
  out <- newEmptyMVar
  forM_ [0 .. workers - 1] $ \w -> forkIO $ do
    let !f = countW w workers
    putMVar out f
  total <- foldM (\s _ -> (s +) <$> takeMVar out) 0 [1 .. workers]
  print total
