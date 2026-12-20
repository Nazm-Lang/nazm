import qualified Data.ByteString.Char8 as B
import qualified Data.Map.Strict as M
import Data.List (foldl', sortBy)
import Data.Ord (comparing)
import System.Environment (getArgs)

main :: IO ()
main = do
  [path] <- getArgs
  text <- B.readFile path
  let ws = B.words text
      counts = foldl' (\m w -> M.insertWith (+) w (1 :: Int) m) M.empty ws
      ranked = sortBy (\(a, x) (b, y) -> compare y x <> compare a b) (M.toList counts)
  print (M.size counts)
  mapM_ (\(w, c) -> B.putStrLn (w <> B.pack (' ' : show c))) (take 10 ranked)
