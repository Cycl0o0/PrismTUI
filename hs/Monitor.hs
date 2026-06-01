{-# LANGUAGE ScopedTypeVariables #-}
-- PrismTUI — system monitor (Haskell; pure functional, IO monad). See ../SPEC.md.
module Main where

import System.IO
import System.Process (createProcess, proc, waitForProcess, callCommand,
                       StdStream(..), CreateProcess(..))
import Control.Concurrent (threadDelay)
import Control.Monad (when)
import Control.Exception (finally, catch, SomeException)
import Data.Char (toLower)
import Data.Time (getZonedTime, formatTime, ZonedTime)
import Data.Time.Format (defaultTimeLocale)
import Text.Printf (printf)

wWidth, histLen, barLen :: Int
wWidth = 30; histLen = 14; barLen = 10

esc0, cyan :: String
esc0 = "\ESC[0m"; cyan = "\ESC[36m"

spark :: [String]
spark = [" ", "\9601", "\9602", "\9603", "\9604", "\9605", "\9606", "\9607", "\9608"]

roundI :: Double -> Int
roundI x = floor (x + 0.5)

readCpu :: IO (Integer, Integer)
readCpu = do
  s <- readFile' "/proc/stat"
  let ws = map read (drop 1 (words (head (lines s)))) :: [Integer]
      idle = ws !! 3 + (if length ws > 4 then ws !! 4 else 0)
  return (sum ws, idle)

readMem :: IO (Double, Double)
readMem = do
  s <- readFile' "/proc/meminfo"
  let m = [ (takeWhile (/= ':') (head ws), ws !! 1)
          | l <- lines s, let ws = words l, length ws >= 2 ]
      total = maybe 0 read (lookup "MemTotal" m) :: Double
      avail = case lookup "MemAvailable" m of
                Just v  -> read v
                Nothing -> maybe 0 read (lookup "MemFree" m)
  return ((total - avail) / 1048576, total / 1048576)

color :: Double -> String
color p
  | p < 50    = "\ESC[32m"
  | p < 80    = "\ESC[33m"
  | otherwise = "\ESC[31m"

pad :: String -> Int -> String
pad s cells = if cells < wWidth then s ++ replicate (wWidth - cells) ' ' else s

box :: String -> String
box content = cyan ++ "\9474" ++ esc0 ++ content ++ cyan ++ "\9474" ++ esc0

draw :: [Double] -> Double -> Bool -> ZonedTime -> IO ()
draw hist pct paused zt = do
  (used, total) <- readMem
  let mempct  = if total > 0 then used / total * 100 else 0
      title   = "\9472 PrismTUI \183 monitor "
      top     = cyan ++ "\9484" ++ title ++ replicate (wWidth - length title) '\9472' ++ "\9488" ++ esc0
      bottom  = cyan ++ "\9492" ++ replicate wWidth '\9472' ++ "\9496" ++ esc0
      pctTxt  = printf "%3d%%" (roundI pct) :: String
      cpuC    = "CPU  " ++ color pct ++ concatMap (\v -> spark !! min 8 (roundI (v / 100 * 8))) hist
                ++ esc0 ++ "  " ++ color pct ++ pctTxt ++ esc0
      fill    = roundI (mempct / 100 * fromIntegral barLen)
      barStr  = concat (replicate fill "\9608") ++ concat (replicate (barLen - fill) "\9617")
      memTxt  = printf "%.1f/%.1f GB" used total :: String
      memC    = "MEM  " ++ color mempct ++ barStr ++ esc0 ++ "  " ++ memTxt
      clk     = formatTime defaultTimeLocale "%H:%M:%S" zt
      tC      = "time " ++ clk ++ (if paused then "  \ESC[33m[PAUSED]" ++ esc0 else "")
      footC   = "[q]uit  [p]ause"
      content = [ box (pad cpuC  (5 + histLen + 2 + length pctTxt))
                , box (pad memC  (5 + barLen  + 2 + length memTxt))
                , box (pad tC    (5 + 8 + (if paused then 10 else 0)))
                , box (pad footC 15) ]
  putStr ("\ESC[H" ++ unlines (top : content) ++ bottom)
  hFlush stdout

-- Drain all currently-available input; return (newPaused, quit?)
drainInput :: Bool -> IO (Bool, Bool)
drainInput paused = do
  ready <- hReady stdin `catch` \(_ :: SomeException) -> return False
  if not ready
    then return (paused, False)
    else do
      c <- hGetChar stdin
      case toLower c of
        'q' -> return (paused, True)
        'p' -> drainInput (not paused)
        _   -> drainInput paused

type St = (Bool, Int, Double, [Double], Integer, Integer)

loop :: St -> IO ()
loop (paused, lastSec, pct, hist, pt, pii) = do
  (paused', quit) <- drainInput paused
  if quit
    then return ()
    else do
      zt <- getZonedTime
      let sec = read (formatTime defaultTimeLocale "%S" zt) :: Int
      (lastSec', pct', hist', pt', pii') <-
        if sec /= lastSec
          then if paused'
                 then return (sec, pct, hist, pt, pii)
                 else do
                   (ct, ci) <- readCpu
                   let dt = ct - pt
                       di = ci - pii
                       p  = if dt > 0 then 100 * fromIntegral (dt - di) / fromIntegral dt else pct
                   return (sec, p, drop 1 hist ++ [p], ct, ci)
          else return (lastSec, pct, hist, pt, pii)
      draw hist' pct' paused' zt
      threadDelay 50000
      loop (paused', lastSec', pct', hist', pt', pii')

main :: IO ()
main = do
  hSetEncoding stdout utf8
  hSetBuffering stdin NoBuffering
  hSetBuffering stdout (BlockBuffering Nothing)
  -- save current tty settings (stty must inherit our real stdin, not a pipe)
  (_, Just hout, _, ph) <- createProcess (proc "stty" ["-g"]) { std_in = Inherit, std_out = CreatePipe }
  old <- (head . lines) <$> hGetContents hout
  _ <- length old `seq` waitForProcess ph
  callCommand "stty -echo -icanon min 0 time 0"
  putStr "\ESC[?25l\ESC[2J"; hFlush stdout
  (do (pt, pii) <- readCpu
      loop (False, -1, 0, replicate histLen 0, pt, pii))
    `finally`
    (do putStr "\ESC[?25h\ESC[2J\ESC[H"; hFlush stdout
        callCommand ("stty " ++ old))
