//
//  DocumentTableSerialize.swift
//  RAGCore
//
//  Created by Andrew Wallace on 28/12/26.
//

import Foundation

struct SerializedTableRow: Sendable, Equatable {
    let rowIndex: Int
    let text: String
    let hasConfidentHeaders: Bool
}

struct SerializedTable: Sendable, Equatable {
    let parentText: String
    let headerRowIndices: Set<Int>
    let rows: [SerializedTableRow]
}

struct DocumentTableSerializer: Sendable {
    func serialize(
        _ table: DocumentTable
    ) -> SerializedTable {
        let allCells = table.rows.flatMap { $0 }

        guard !allCells.isEmpty else {
            return SerializedTable(
                parentText: "",
                headerRowIndices: [],
                rows: []
            )
        }

        let grid = TableGrid(cells: allCells)

        let effectiveHeaders: Set<Int>
        if !table.headerRowIndices.isEmpty {
            effectiveHeaders = Set(
                table.headerRowIndices.filter {
                    grid.rowRange.contains($0)
                }
            )
        } else {
            effectiveHeaders = inferHeaderRows(in: grid)
        }

        let parentText = formatParentTable(grid: grid)

        // If header cells overlap ambiguously, fallback to raw rows
        let headerAmbiguous = effectiveHeaders.contains {
            grid.ambiguousRows.contains($0)
        }

        let hasUsableHeaders = !effectiveHeaders.isEmpty && !headerAmbiguous
        let columnHeaders =
            hasUsableHeaders
            ? buildColumnHeaders(
                grid: grid,
                headerRows: effectiveHeaders.sorted()
            ) : [:]

        var serializedRows: [SerializedTableRow] = []

        for rowIndex in grid.rowRange {
            if hasUsableHeaders, effectiveHeaders.contains(rowIndex) {
                continue
            }

            guard
                let row = serializeRow(
                    rowIndex: rowIndex,
                    grid: grid,
                    columnHeaders: columnHeaders,
                    hasTableHeaders: hasUsableHeaders
                )

            else {
                continue
            }
            serializedRows.append(row)
        }

        return SerializedTable(
            parentText: parentText,
            headerRowIndices: hasUsableHeaders ? effectiveHeaders : [],
            rows: serializedRows
        )
    }

    // MARK: - Header Inference

    private func inferHeaderRows(
        in grid: TableGrid
    ) -> Set<Int> {
        guard grid.rowRange.count >= 2, grid.columnRange.count >= 2 else {
            return []
        }

        let firstRow = grid.rowRange.lowerBound

        guard
            isPlausibleHeaderRow(firstRow, in: grid),
            hasContent(
                in: (firstRow + 1)...grid.rowRange.upperBound,
                grid: grid
            )
        else {
            return []
        }

        var headers: Set<Int> = [firstRow]

        let secondRow = firstRow + 1
        if grid.rowRange.count >= 3,
            grid.hasHorizontalSpan(inRow: firstRow),
            isPlausibleHeaderRow(secondRow, in: grid),
            hasContent(
                in: (secondRow + 1)...grid.rowRange.upperBound,
                grid: grid
            )
        {
            headers.insert(secondRow)
        }

        return headers
    }

    private func isPlausibleHeaderRow(
        _ row: Int,
        in grid: TableGrid
    ) -> Bool {
        let nonEmpty = grid.distinctCells(inRow: row)
            .filter { !$0.text.isEmpty }

        // A single full-width cell is a title/caption banner, not column headers.
        guard nonEmpty.count >= 2 else {
            return false
        }

        return nonEmpty.allSatisfy { cell in
            cell.text.count <= 80 && !looksLikeDataValue(cell.text)
        }
    }

    private func hasContent(
        in rows: ClosedRange<Int>,
        grid: TableGrid
    ) -> Bool {
        rows.contains { row in
            grid.distinctCells(inRow: row).contains { !$0.text.isEmpty }
        }
    }

    private func looksLikeDataValue(
        _ text: String
    ) -> Bool {
        let patterns = [
            // Numeric values, percentages and currency symbols.
            #"^[\d.,\s%€$£+-]+$"#,

            // Currency codes before amounts.
            #"^(?:EUR|USD|GBP|CHF)\s*[\d.,]+"#,

            // Currency codes and units after amounts.
            #"^[\d.,]+\s*(?:EUR|USD|GBP|CHF|%|days|months|years)\b"#,

            // ISO-style dates.
            #"^\d{4}[-/]\d{1,2}[-/]\d{1,2}$"#,

            // Common numeric date formats.
            #"^\d{1,2}[-/.]\d{1,2}[-/.]\d{2,4}$"#,
        ]

        return patterns.contains { pattern in
            text.range(
                of: pattern,
                options: [.regularExpression, .caseInsensitive]
            ) != nil
        }
    }

    // MARK: - Column Header Mapping

    private func buildColumnHeaders(
        grid: TableGrid,
        headerRows: [Int]
    ) -> [Int: String] {
        var result: [Int: String] = [:]

        for col in grid.columnRange {
            var parts: [String] = []

            for row in headerRows {
                guard let text = grid.text(row: row, col: col),
                    !text.isEmpty
                else {
                    continue
                }

                // Avoid duplicating labels from vertically merged header cells
                if parts.last != text {
                    parts.append(text)
                }
            }

            if !parts.isEmpty {
                result[col] = parts.joined(separator: " > ")
            }
        }

        return result
    }

    // MARK: - Row Serialization
    private func serializeRow(
        rowIndex: Int,
        grid: TableGrid,
        columnHeaders: [Int: String],
        hasTableHeaders: Bool
    ) -> SerializedTableRow? {
        let cells = grid.distinctCells(inRow: rowIndex)

        guard cells.contains(where: { !$0.text.isEmpty }) else {
            return nil
        }

        // No confident headers: preserve raw column order without inventing labels.
        if !hasTableHeaders {
            let text = grid.columnRange
                .map { grid.text(row: rowIndex, col: $0) ?? "" }
                .joined(separator: "\t")
                .trimmingCharacters(in: .whitespacesAndNewlines)

            guard !text.isEmpty else {
                return nil
            }

            return SerializedTableRow(
                rowIndex: rowIndex,
                text: text,
                hasConfidentHeaders: false
            )
        }

        var lines: [String] = []
        var allLabeled = true

        for cell in cells {
            guard !cell.text.isEmpty else {
                continue
            }

            let headersForCell = cell.columnRange
                .compactMap { columnHeaders[$0] }
                .reduce(into: [String]()) { acc, label in
                    if acc.last != label {
                        acc.append(label)
                    }
                }

            if !headersForCell.isEmpty {
                lines.append(
                    "\(headersForCell.joined(separator: " / ")): \(cell.text)"
                )
            } else {
                allLabeled = false
                lines.append("Unlabeled: \(cell.text)")
            }
        }

        guard !lines.isEmpty else {
            return nil
        }

        return SerializedTableRow(
            rowIndex: rowIndex,
            text: lines.joined(separator: "\n"),
            hasConfidentHeaders: allLabeled
        )
    }

    // MARK: - Parent Representation

    private func formatParentTable(
        grid: TableGrid
    ) -> String {
        grid.rowRange.compactMap { row -> String? in
            let rowValues = grid.columnRange.map { col in
                grid.text(row: row, col: col) ?? ""
            }

            guard rowValues.contains(where: { !$0.isEmpty }) else {
                return nil
            }

            return rowValues.joined(separator: "\t")
        }
        .joined(separator: "\n")
    }
}

// MARK: - Logical Grid

private struct CellKey: Hashable {
    let row: Int
    let col: Int
}

private struct GridCell {
    let id: Int
    let text: String
    let columnRange: ClosedRange<Int>
}

private struct TableGrid {
    let rowRange: ClosedRange<Int>
    let columnRange: ClosedRange<Int>
    let ambiguousRows: Set<Int>

    private let lookup: [CellKey: GridCell]

    init(cells: [DocumentTableCell]) {
        var minRow = Int.max
        var maxRow = Int.min
        var minCol = Int.max
        var maxCol = Int.min

        var lookup: [CellKey: GridCell] = [:]
        var ambiguousRows: Set<Int> = []

        for (index, cell) in cells.enumerated() {
            let gridCell = GridCell(
                id: index,
                text: cell.text.trimmingCharacters(in: .whitespacesAndNewlines),
                columnRange: cell.columnRange
            )

            minRow = min(minRow, cell.rowRange.lowerBound)
            maxRow = max(maxRow, cell.rowRange.upperBound)
            minCol = min(minCol, cell.columnRange.lowerBound)
            maxCol = max(maxCol, cell.columnRange.upperBound)

            for r in cell.rowRange {
                for c in cell.columnRange {
                    let key = CellKey(row: r, col: c)
                    if let existing = lookup[key],
                        existing.id != gridCell.id,
                        !existing.text.isEmpty,
                        !gridCell.text.isEmpty,
                        existing.text != gridCell.text
                    {
                        ambiguousRows.insert(r)
                    }

                    lookup[key] = gridCell
                }
            }
        }

        self.rowRange = minRow...maxRow
        self.columnRange = minCol...maxCol
        self.lookup = lookup
        self.ambiguousRows = ambiguousRows
    }

    func text(row: Int, col: Int) -> String? {
        lookup[CellKey(row: row, col: col)]?.text
    }

    func distinctCells(inRow row: Int) -> [GridCell] {
        var seen: Set<Int> = []
        var ordered: [GridCell] = []

        for col in columnRange {
            guard let cell = lookup[CellKey(row: row, col: col)] else {
                continue
            }

            if seen.insert(cell.id).inserted {
                ordered.append(cell)
            }
        }

        return ordered
    }

    func hasHorizontalSpan(inRow row: Int) -> Bool {
        distinctCells(inRow: row).contains { cell in
            cell.columnRange.count > 1 && !cell.text.isEmpty
        }
    }
}
