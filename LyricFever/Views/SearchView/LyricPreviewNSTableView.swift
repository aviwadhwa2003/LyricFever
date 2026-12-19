//
//  LyricPreviewNSTableView.swift
//  Lyric Fever
//
//  Created by Salman Navroz on 4/2/26.
//

import SwiftUI

struct LyricPreviewNSTableView: NSViewRepresentable {
    let lyrics: [LyricLine]
    let onEscape: () -> Void
    let onReturn: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        let tableView = SearchTableView()

        let timeCol = NSTableColumn(identifier: .init("time"))
        timeCol.title = ""
        // Just wide enough for "00:00".
        timeCol.width = 40
        timeCol.minWidth = 40
        timeCol.maxWidth = 40
        tableView.addTableColumn(timeCol)

        let wordsCol = NSTableColumn(identifier: .init("words"))
        wordsCol.title = ""
        wordsCol.resizingMask = .autoresizingMask
        tableView.addTableColumn(wordsCol)

        tableView.delegate = context.coordinator
        tableView.dataSource = context.coordinator
        tableView.headerView = nil
        tableView.backgroundColor = .black
        tableView.allowsMultipleSelection = false
        tableView.selectionHighlightStyle = .none
        // Compact and flush with the edges, like a stack of text.
        tableView.style = .plain
        tableView.intercellSpacing = NSSize(width: 6, height: 0)
        tableView.rowHeight = 16
        // Long lines wrap onto a second row instead of being cut off.
        tableView.usesAutomaticRowHeights = true

        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        return scrollView
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        guard let tableView = nsView.documentView as? SearchTableView else { return }
        tableView.onEscape = onEscape
        tableView.onReturn = onReturn

        guard context.coordinator.lyrics.map(\.id) != lyrics.map(\.id) else { return }
        context.coordinator.lyrics = lyrics
        tableView.reloadData()
        DispatchQueue.main.async {
            tableView.sizeLastColumnToFit()
            // A newly picked result starts from its first line, not where the last one was scrolled to.
            if tableView.numberOfRows > 0 {
                tableView.scrollRowToVisible(0)
            }
        }
    }

    class Coordinator: NSObject {
        var lyrics: [LyricLine] = []
    }
}

extension LyricPreviewNSTableView.Coordinator: NSTableViewDataSource {
    func numberOfRows(in tableView: NSTableView) -> Int {
        lyrics.count
    }
}

extension LyricPreviewNSTableView.Coordinator: NSTableViewDelegate {
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < lyrics.count else { return nil }
        let lyric = lyrics[row]

        let text: String
        switch tableColumn?.identifier.rawValue {
        case "time":
            let totalSeconds = Int(lyric.startTimeMS) / 1000
            let m = totalSeconds / 60
            let s = totalSeconds % 60
            text = String(format: "%02d:%02d", m, s)
        case "words":
            text = lyric.words
        default:
            text = ""
        }

        // A time sits centred beside a lyric that wraps.
        let cell = SearchLabelCellView(text: text, wraps: tableColumn?.identifier.rawValue == "words")
        cell.textField?.textColor = .labelColor
        return cell
    }
}
