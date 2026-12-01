<!-- v1.0.0 -->

<h1 align="center">
  <img src="./logo.png" width="20%" alt="LyricChiller app icon" />
  <br />
  LyricChiller
</h1>

<h3 align="center"><i>Synced lyrics for the music you love</i></h3>

<p align="center">
  A community-maintained continuation of <a href="https://github.com/aviwad/LyricFever">LyricFever</a> for macOS.
</p>

## Screenshots

<table align="center" border="0" cellpadding="8" cellspacing="0">
  <tr>
    <td align="center">
      <img src="https://github.com/user-attachments/assets/a890b685-b4b4-45cc-918c-1184aa10d1bd" width="420" alt="LyricChiller menu bar and floating lyric windows" />
    </td>
    <td align="center">
      <img src="https://github.com/user-attachments/assets/e3c2c5f1-3d2b-4f7c-9893-d4613340943e" width="420" alt="LyricChiller screenshot" />
    </td>
  </tr>
  <tr>
    <td align="center">
      <img src="https://github.com/user-attachments/assets/d1ceea06-f56e-44b3-a2db-b66ac6a95d65" width="420" alt="LyricChiller screenshot" />
    </td>
    <td align="center">
      <img src="https://github.com/user-attachments/assets/2aae8faf-74a3-41bb-a8f7-2e9774489f17" width="420" alt="LyricChiller screenshot" />
    </td>
  </tr>
</table>

## 📦 Installation

### Direct Download

LyricChiller requires **macOS 15 Sequoia or later**.

1. Download the latest disk image from [GitHub Releases](https://github.com/gitmichaelqiu/LyricChiller/releases).
2. Open the disk image and drag LyricChiller to the Applications folder.
3. Open LyricChiller and follow the setup steps to choose a music player and lyric source.

If macOS blocks the first launch, open **System Settings → Privacy & Security** and follow the prompt to allow the app you downloaded from the official releases page.

## Features

- Show synced lyrics and song details in the menu bar, a floating Karaoke window, or fullscreen.
- Fetch lyrics from LRCLIB, Spotify, or NetEase. Spotify lyrics login is optional; LRCLIB and NetEase do not require an account.
- Translate lyrics and show romanization when available.
- Customize the Karaoke window’s font and background.
- Cache lyrics locally so they remain available offline.
- Assign keyboard shortcuts to common actions.

## Player Support

Select Spotify, Apple Music, or **Any Player** in Settings. Any Player reads the Now Playing information that music apps expose to macOS; available track details and controls depend on the player.

## ⚠️ Issues and Suggestions

Report bugs and suggest improvements in [GitHub Issues](https://github.com/gitmichaelqiu/LyricChiller/issues). When reporting an Any Player issue, include the music app and whether macOS shows its current track in Now Playing.

## 🤝 Contributing

Contributions are welcome. Please read the [contribution guide](CONTRIBUTING.md) before opening a pull request.

## 🙏 Acknowledgements

LyricChiller continues the work of [LyricFever](https://github.com/aviwad/LyricFever) by Avi Wadhwa. Thank you to contributors who have helped with translations and improvements, including [InTheManXG](https://github.com/InTheManXG), ARui-tw, and [lcandy2](https://github.com/lcandy2).

Thanks to the maintainers of [Sparkle](https://github.com/sparkle-project/Sparkle), [Amplitude](https://amplitude.com), [ColorKit-macOS](https://github.com/aviwad/ColorKit-macOS) and its upstream [ColorKit](https://github.com/Boris-Em/ColorKit), [StringMetric.swift](https://github.com/autozimu/StringMetric.swift), [KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts), and [MeCab-Swift](https://github.com/shinjukunian/Mecab-Swift). The app also uses ObservableDefaults by fatbobman and the ChineseConversion class (SwiftlyOpenCC) by LyricsX/ddddxxx.

Thanks to [tranxuanthang](https://github.com/tranxuanthang) for [LRCLIB](https://lrclib.net), NetEase and the [NetEase API](https://neteasecloudmusicapi-ten-wine.vercel.app), [LyricsX/MxIris](https://github.com/LyricsX/MxIris) for the Spotify TOTP fix and NetEase lyric provider, [jayasme](https://github.com/jayasme/) for the [LRC Lyric Parser](https://github.com/jayasme/SpotlightLyrics), and the MusicBrainz and Cover Art Archive projects. Thanks also to Cindori for the SwiftUI `NSPanel` write-up, [f728743](https://github.com/f728743) for the mesh gradient view, Christian Selig for the image color averaging technique, and the Stack Overflow contributors whose snippets helped this project.

## ⭐ Support This Project

If LyricChiller is useful to you, you can support its continued development by [starring the repository](https://github.com/gitmichaelqiu/LyricChiller).

## License

LyricChiller is available under the [MIT License](LICENSE).
