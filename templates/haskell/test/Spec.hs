module Main (main) where

import Lib (greet)
import Test.Hspec

main :: IO ()
main = hspec $ do
  describe "greet" $ do
    it "greets Haskell" $
      greet "Haskell" `shouldBe` "Hello, Haskell!"
