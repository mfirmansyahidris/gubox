import AppKit
import GuBoxKit
import GuBoxNetwork
import SwiftUI

/// The log itself. An AppKit table: it only makes the rows on screen, so a long log
/// costs no more to show than a short one.
struct NetworkLogTable: NSViewRepresentable {
    let model: NetworkRecorder

    func makeCoordinator() -> Coordinator { Coordinator(model) }

    func makeNSView(context: Context) -> NSScrollView {
        let table = NSTableView()
        for column in Column.allCases {
            let item = NSTableColumn(identifier: .init(column.rawValue))
            item.title = column.title
            item.width = column.width
            item.minWidth = 40
            item.resizingMask = column == .url ? [.autoresizingMask, .userResizingMask] : .userResizingMask
            table.addTableColumn(item)
        }
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.rowHeight = 20
        table.style = .fullWidth
        table.allowsColumnReordering = false
        table.dataSource = context.coordinator
        table.delegate = context.coordinator
        context.coordinator.table = table
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.show(model.visible, log: model.log, selection: model.selection)
    }

    enum Column: String, CaseIterable {
        case time, process, type, url, duration

        var title: String {
            switch self {
            case .time: L10n.NetworkAnalyzer.time
            case .process: L10n.NetworkAnalyzer.process
            case .type: L10n.NetworkAnalyzer.type
            case .url: L10n.NetworkAnalyzer.url
            case .duration: L10n.NetworkAnalyzer.duration
            }
        }

        var width: CGFloat {
            switch self {
            case .time: 92
            case .process: 130
            case .type: 88
            case .url: 340
            case .duration: 80
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        weak var table: NSTableView?
        private let model: NetworkRecorder
        private var rows: [Int] = []
        private var log = RequestLog()
        private var isUpdating = false
        private let font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        private let time: DateFormatter = {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "HH:mm:ss.SSS"
            return formatter
        }()

        init(_ model: NetworkRecorder) { self.model = model }

        func show(_ rows: [Int], log: RequestLog, selection: Int?) {
            guard let table else { return }
            // Follow the newest line, unless the user has scrolled up.
            let follows = table.visibleRect.maxY >= table.bounds.maxY - 30
            self.rows = rows
            self.log = log
            isUpdating = true
            table.reloadData()
            if let selection, let row = row(of: selection) {
                table.selectRowIndexes([row], byExtendingSelection: false)
            } else {
                table.deselectAll(nil)
            }
            isUpdating = false
            if follows, !rows.isEmpty { table.scrollRowToVisible(rows.count - 1) }
        }

        private func row(of id: Int) -> Int? {
            var low = 0, high = rows.count
            while low < high {
                let middle = (low + high) / 2
                if rows[middle] < id { low = middle + 1 } else { high = middle }
            }
            return low < rows.count && rows[low] == id ? low : nil
        }

        func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

        func tableView(_ table: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
            guard let column, let kind = Column(rawValue: column.identifier.rawValue),
                  rows.indices.contains(row), let entry = log[id: rows[row]] else { return nil }
            let cell = table.makeView(withIdentifier: column.identifier, owner: nil) as? NSTableCellView ?? makeCell(column.identifier)
            let field = cell.textField!
            field.textColor = kind == .process || (kind == .url && entry.method != nil) ? .labelColor : .secondaryLabelColor
            switch kind {
            case .time: field.stringValue = time.string(from: entry.start)
            case .process: field.stringValue = entry.process
            case .type:
                let kind = entry.method ?? (entry.failure == nil ? L10n.NetworkAnalyzer.connection : L10n.NetworkAnalyzer.failed)
                field.stringValue = entry.status.map { "\(kind) \($0)" } ?? kind
                if entry.isSuspicious { field.stringValue = L10n.NetworkAnalyzer.suspicious }
                if entry.isError || entry.isSuspicious { field.textColor = .systemRed }
            case .url: field.stringValue = entry.url
            case .duration:
                field.stringValue = entry.duration.map { L10n.NetworkAnalyzer.milliseconds(Int(($0 * 1000).rounded())) } ?? ""
            }
            return cell
        }

        func tableView(_ table: NSTableView, didAdd view: NSTableRowView, forRow row: Int) {
            let isSuspicious = rows.indices.contains(row) && log[id: rows[row]]?.isSuspicious == true
            view.backgroundColor = isSuspicious ? .systemRed.withAlphaComponent(0.15) : .clear
        }

        private func makeCell(_ id: NSUserInterfaceItemIdentifier) -> NSTableCellView {
            let cell = NSTableCellView()
            let field = NSTextField(labelWithString: "")
            field.font = font
            field.lineBreakMode = .byTruncatingTail
            field.translatesAutoresizingMaskIntoConstraints = false
            cell.identifier = id
            cell.textField = field
            cell.addSubview(field)
            NSLayoutConstraint.activate([
                field.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
                field.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
                field.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
            ])
            return cell
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !isUpdating, let table else { return }
            model.selection = rows.indices.contains(table.selectedRow) ? rows[table.selectedRow] : nil
        }
    }
}
