#!/bin/bash
# Standalone checks for synthetic metadata and lyrics. Run from a macOS terminal.
set -eu
cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
tests=Tests
swiftc LyricFever/{Services/TextSimilarity,LyricProvider/PlayingSong,LyricProvider/QQMusic/QQMusicModels}.swift \
    "$tests/PlayingSongChecks.swift" -o "$tmp/matching"
"$tmp/matching"

if [[ $# -eq 2 ]]; then
    # Optional arguments are Xcode's Release products and SourcePackages/checkouts.
    set -- LyricFever/LyricProvider/LRCLIB/LRCLIB{Lyricsfile,Lyrics,Extensions}.swift \
        -I "$1" -I "$2/Yams/Sources/CYaml/include" "$1/CYaml.o" "$1/Yams.o"
elif [[ $# -ne 0 ]]; then
    exit 2
fi
swiftc LyricFever/Models/{LyricLine.swift,LyricsParser/*.swift} \
    LyricFever/LyricProvider/{PetitLyrics/PetitLyricsParser,SpicyLyrics/SpicyLyricsModels}.swift \
    LyricFever/Views/SearchView/LyricPreviewNSTableView.swift \
    "$@" "$tests/TimestampRegression.swift" -o "$tmp/timestamps"
"$tmp/timestamps"

swiftc LyricFever/Views/MenubarLabelView/MenubarText.swift "$tests/MenubarChecks.swift" -o "$tmp/layout"
"$tmp/layout"

swiftc LyricFever/Models/{LyricLine,NetworkFetchReturn}.swift "$tests/PlaybackChecks.swift" -o "$tmp/playback"
"$tmp/playback"
