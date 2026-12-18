module Main

import Data.List
import Data.SortedMap
import Data.String
import System
import System.File

-- No hash map in base or contrib: Data.SortedMap (a balanced tree) is the standard map.
count : SortedMap String Int -> List String -> SortedMap String Int
count m [] = m
count m (w :: ws) = count (insertWith (+) w 1 m) ws

readLines : File -> SortedMap String Int -> IO (SortedMap String Int)
readLines h m = do
  eof <- fEOF h
  if eof
    then pure m
    else do
      Right line <- fGetLine h
        | Left _ => pure m
      let m' = count m (words line)
      readLines h m'

order : (String, Int) -> (String, Int) -> Ordering
order (w1, c1) (w2, c2) = case compare c2 c1 of
  EQ => compare w1 w2
  o => o

main : IO ()
main = do
  [_, path] <- getArgs
    | _ => putStrLn "usage: words FILE"
  Right h <- openFile path Read
    | Left err => printLn err
  m <- readLines h empty
  closeFile h
  printLn (length (SortedMap.toList m))
  for_ (take 10 (sortBy order (SortedMap.toList m))) $ \(w, c) =>
    putStrLn (w ++ " " ++ show c)
