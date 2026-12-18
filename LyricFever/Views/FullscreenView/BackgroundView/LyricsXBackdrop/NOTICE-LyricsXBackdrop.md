# LyricsXBackdrop

Most files in this folder are taken from
[LyricsX](https://github.com/MxIris-LyricsX-Project/LyricsX)
(`LyricsXPackage/Sources/AppleMusicLyricsPanel/`), which is licensed under the Mozilla Public
License 2.0 (`LICENSE-MPL-2.0.txt`). Each such file carries a header saying where it came from and
that it was modified. The MPL applies to those files; the rest of Lyric Fever stays MIT.

Not taken from LyricsX, on purpose:

- **Mesh presets.** LyricsX's `ArtworkBackdropMeshPresets.swift` holds tables extracted from Apple's
  MediaCoreUI. `ArtworkBackdropMeshPresets.swift` here is written for Lyric Fever (smooth generated
  warps, same interface).
- **Colour grading.** The red/blue grade in LyricsX is fitted to a colour lookup table from Apple's
  framework. Its constants are replaced with neutral values and the grade is off.

Changes made to the copied files:

- `ArtworkBackdropRenderer.swift`: frame diagnostics, logging and signposts removed.
- `NowPlayingBackdropPipeline.swift`: loads the app's default Metal library.
- `NowPlayingBackdropShaders.metal`: only the Now Playing backdrop section; a luminance cap is added
  to the last stage so white lyrics stay readable (at least 5:1) on any cover.
- `ArtworkBackdropTextureState.swift`: the one struct taken from LyricsX's legacy pipeline file.
- `AppleMusicLyrics.swift`: new, a namespace and stand-in diagnostics switch.
