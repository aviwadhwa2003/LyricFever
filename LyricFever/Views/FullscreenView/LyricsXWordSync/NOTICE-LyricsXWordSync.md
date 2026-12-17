# LyricsXWordSync

The CALayer line renderer in this folder is taken from
[LyricsX](https://github.com/MxIris-LyricsX-Project/LyricsX)
(`LyricsXPackage/Sources/AppleMusicLyricsPanel/`), licensed under the Mozilla Public License 2.0
(the licence text is in `../BackgroundView/LyricsXBackdrop/LICENSE-MPL-2.0.txt`). Each such file
carries a header naming its source. The MPL applies to those files; the rest of Lyric Fever stays MIT.

Written for Lyric Fever, not from LyricsX: `LyricWordSyncHost.swift`, `SynchronizedTextTiming.swift`
(the same shape as LyricsKit's `SynchronizedTextTiming`, filled from `LyricLine.wordTimings`) and
`NOTICE.md`.

Changes to the copied files:

- `SyncedLyricsLineContentLayer.swift`: logging and signposts (OSToolbox) removed.
- `LineTextLayout.swift`, `LyricsTextRenderer.swift`: use `AppleMusicLyrics.SynchronizedTextTiming`
  instead of LyricsKit's type; the LyricsKit helper extension is removed.
- `AnimationPlans.swift`: the scroll-anchor helper (needs LyricsX's scroll code) is removed.

Not copied: LyricsX's scroll, row, translation and panel code. Lyric Fever keeps its own.
