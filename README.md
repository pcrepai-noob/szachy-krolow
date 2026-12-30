# Szachy Królów Polski

Source code of the iPhone chess game *Szachy Królów Polski* by G.O.T Developer Studio. Swift 6, SwiftUI, RealityKit, iOS 26.

Licensed under the GNU General Public License v3 (see `LICENSE`). The chess engine is [Stockfish 19](https://github.com/official-stockfish/Stockfish/tree/sf_19), also GPLv3; its sources are in `Packages/StockfishKit` and are unmodified. See `NOTICE` and `Packages/StockfishKit/VENDOR.md`.

## What is not here

3D models, artwork, portraits, sounds and the app icon have separate licences and are not part of this repository. Without them the project compiles, but the 3D board has no figures.

## Build

Requires Xcode with the iOS 26 SDK and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
mkdir -p Assets-private/{nets,pieces,GrunwaldArena,portraits,scene}
curl -L -o Assets-private/nets/nn-1a298aa575a0.nnue https://tests.stockfishchess.org/api/nn/nn-1a298aa575a0.nnue
xcodegen generate
open SzachyKrolow.xcodeproj
```

Set your own development team to run on a device. `npm test` runs the ChessCore, StockfishKit and GameFlow tests; the engine tests need the network file above.
