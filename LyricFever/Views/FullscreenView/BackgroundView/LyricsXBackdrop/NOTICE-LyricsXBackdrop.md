# LyricsXBackdrop

Most files in this folder are taken from
[LyricsX](https://github.com/MxIris-LyricsX-Project/LyricsX)
(`LyricsXPackage/Sources/AppleMusicLyricsPanel/`), which is licensed under the Mozilla Public
License 2.0 (`LICENSE-MPL-2.0.txt`). Each such file carries a header saying where it came from and
that it was modified. The MPL applies to those files; the rest of Lyric Fever stays MIT.

Not taken from LyricsX, on purpose:

- **Mesh presets.** LyricsX's `ArtworkBackdropMeshPresets.swift` holds tables extracted from Apple's
  MediaCoreUI. `ArtworkBackdropMeshPresets.swift` here is written for Lyric Fever (smooth warps
  generated procedurally, same interface).
- **Colour grading.** The red/blue grade in LyricsX is fitted to a colour lookup table from Apple's
  framework, so the grading stage is removed.

Changes made to the copied files:

- `ArtworkBackdropRenderer.swift`: frame diagnostics, logging, signposts and the timing around
  them removed.
- `ArtworkGradientConfiguration.swift`: only the frame-rate policy and the animation clock are kept.
- Other members Lyric Fever does not call are removed from the copied files.
- `NowPlayingBackdropPipeline.swift`: loads the app's default Metal library.
- `NowPlayingBackdropShaders.metal`: only the Now Playing backdrop section; a luminance cap is added
  to the last stage so white lyrics stay readable (at least 3.4:1) on any cover.
- `NowPlayingBackdropConfiguration.swift`: smaller blur radius, lighter darkening, and a finer mesh
  so the folds stay smooth.
- `ArtworkBackdropTextureState.swift`: the one struct taken from LyricsX's legacy pipeline file.
- `AppleMusicLyrics.swift`: new, a namespace and stand-in diagnostics switch.
