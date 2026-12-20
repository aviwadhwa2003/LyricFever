//
//  SearchResultsNSTableView.swift
//  Lyric Fever
//
//  Created by Salman Navroz on 4/2/26.
//

import SwiftUI

struct SearchResultsNSTableView: NSViewRepresentable {
    let results: [SongResult]
    @Binding var selectedID: UUID?
    /// Return or a double-click on a result.
    let onUse: () -> Void
    let onEscape: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        let tableView = SearchTableView()

        for (id, title) in [
            ("provider", "Lyric Provider"),
            ("song", "Song Name"),
            ("album", "Album Name"),
            ("artist", "Artist Name"),
            ("wordSync", "Word Synced")
        ] {
            let col = NSTableColumn(identifier: .init(id))
            col.title = title
            col.resizingMask = .autoresizingMask
            if id == "wordSync" {
                col.width = 90
                col.minWidth = 90
                col.maxWidth = 100
                col.headerCell.alignment = .center
            }
            tableView.addTableColumn(col)
        }

        tableView.delegate = context.coordinator
        tableView.dataSource = context.coordinator
        tableView.allowsMultipleSelection = false
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.style = .inset
        // Share the width between the columns, rather than leaving it all to the last one.
        tableView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle

        tableView.target = context.coordinator
        tableView.doubleAction = #selector(Coordinator.useClickedRow(_:))

        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        return scrollView
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        let c = context.coordinator
        c.parent = self

        guard let tableView = nsView.documentView as? SearchTableView else { return }
        tableView.onEscape = { c.parent.onEscape() }
        tableView.onReturn = { c.parent.onUse() }

        // Selection changes made here must not be written back into the binding mid-update.
        c.isUpdating = true
        defer { c.isUpdating = false }

        if c.results.map(\.id) != results.map(\.id) {
            c.results = results
            tableView.reloadData()
            // The order may have changed under the selection, so bring it back into view.
            c.revealedID = nil
        }

        if let selectedID, let idx = results.firstIndex(where: { $0.id == selectedID }) {
            if tableView.selectedRow != idx {
                tableView.selectRowIndexes(IndexSet(integer: idx), byExtendingSelection: false)
            }
            if c.revealedID != selectedID {
                c.revealedID = selectedID
                // The preview bar shrinks the table, which can leave the selected row below it.
                DispatchQueue.main.async {
                    nsView.layoutSubtreeIfNeeded()
                    tableView.scrollRowToVisible(idx)
                }
            }
        } else {
            c.revealedID = nil
            tableView.deselectAll(nil)
        }
    }

    class Coordinator: NSObject {
        var parent: SearchResultsNSTableView
        var results: [SongResult] = []
        var isUpdating = false
        var revealedID: UUID? = nil

        init(_ parent: SearchResultsNSTableView) {
            self.parent = parent
        }

        @MainActor @objc func useClickedRow(_ tableView: NSTableView) {
            // Not the header or the empty space below the rows.
            guard tableView.clickedRow >= 0 else { return }
            parent.onUse()
        }
    }
}

/// A table that passes on Return and Escape; a plain `NSTableView` never reaches SwiftUI's
/// `onExitCommand`.
final class SearchTableView: NSTableView {
    var onEscape: (() -> Void)? = nil
    var onReturn: (() -> Void)? = nil

    // A table view doesn't turn the Escape key into `cancelOperation` by itself.
    override func keyDown(with event: NSEvent) {
        // 36 is Return, 76 the keypad's Enter.
        if event.keyCode == 36 || event.keyCode == 76, let onReturn {
            onReturn()
        } else if event.keyCode == 53 {
            cancelOperation(nil)
        } else {
            super.keyDown(with: event)
        }
    }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}

/// A label inside an `NSTableCellView`. A bare `NSTextField` returned as the cell is stretched to
/// the row's height and draws its text at the top.
final class SearchLabelCellView: NSTableCellView {
    /// - Parameter wraps: Wrap onto more lines, for tables with automatic row heights. Otherwise
    ///   the single line is truncated and centred in the row.
    init(text: String, wraps: Bool = false) {
        super.init(frame: .zero)
        let label = wraps ? NSTextField(wrappingLabelWithString: text) : NSTextField(labelWithString: text)
        label.isSelectable = false
        if !wraps {
            label.lineBreakMode = .byTruncatingTail
        }
        label.translatesAutoresizingMaskIntoConstraints = false
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        addSubview(label)
        // Lets AppKit turn the text white when the row is selected.
        textField = label

        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor),
            label.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
        if wraps {
            NSLayoutConstraint.activate([
                label.topAnchor.constraint(equalTo: topAnchor),
                label.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor)
            ])
        } else {
            label.centerYAnchor.constraint(equalTo: centerYAnchor).isActive = true
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

extension SearchResultsNSTableView.Coordinator: NSTableViewDataSource {
    func numberOfRows(in tableView: NSTableView) -> Int {
        results.count
    }
}
extension SearchResultsNSTableView.Coordinator: NSTableViewDelegate {
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < results.count else { return nil }
        let result = results[row]
        let text: String
        switch tableColumn?.identifier.rawValue {
        case "provider":
            text = result.lyricType
        case "song":
            text = result.songName
        case "album":
            text = result.albumName
        case "artist":
            text = result.artistName
        case "wordSync":
            text = result.isWordSynced ? "✓" : ""
        default:         
            text = ""
        }
        let cell = SearchLabelCellView(text: text)
        // The full text of a truncated name.
        cell.toolTip = text
        if tableColumn?.identifier.rawValue == "wordSync" {
            cell.textField?.alignment = .center
        }
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !isUpdating, let tv = notification.object as? NSTableView else { return }
        let row = tv.selectedRow
        if row >= 0, row < results.count {
            parent.selectedID = results[row].id
        } else {
            parent.selectedID = nil
        }
    }
}
