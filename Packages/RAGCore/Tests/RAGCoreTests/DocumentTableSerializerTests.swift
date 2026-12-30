//
//  DocumentTableSerializerTests.swift
//  RAGCore
//
//  Created by Andrew Wallace on 28/12/26.
//

import Testing
@testable import RAGCore

@Suite("DocumentTableSerializer")
struct DocumentTableSerializerTests {
    private let serializer = DocumentTableSerializer()

    @Test("Single header row labels each data row and skips header as child")
    func singleHeaderRow() {
        let table = DocumentTable(
            rows: [
                [
                    cell("Criterion", r: 0...0, c: 0...0),
                    cell("Minimum requirement", r: 0...0, c: 1...1),
                    cell("Evidence", r: 0...0, c: 2...2),
                ],
                [
                    cell("F1", r: 1...1, c: 0...0),
                    cell("EUR 600,000 turnover", r: 1...1, c: 1...1),
                    cell("Financial statements", r: 1...1, c: 2...2),
                ],
                [
                    cell("F2", r: 2...2, c: 0...0),
                    cell("3 completed projects", r: 2...2, c: 1...1),
                    cell("Project references", r: 2...2, c: 2...2),
                ],
            ],
            headerRowIndices: [0]
        )

        let serialized = serializer.serialize(table)

        #expect(serialized.headerRowIndices == [0])
        #expect(serialized.rows.count == 2)
        #expect(serialized.rows[0].rowIndex == 1)
        #expect(serialized.rows[0].hasConfidentHeaders)
        #expect(
            serialized.rows[0].text == """
            Criterion: F1
            Minimum requirement: EUR 600,000 turnover
            Evidence: Financial statements
            """
        )
        #expect(serialized.parentText.contains("Criterion\tMinimum requirement\tEvidence"))
    }

    @Test("Two-level merged header composes parent > child column paths")
    func twoLevelMergedHeader() {
        let table = DocumentTable(
            rows: [
                [
                    cell("Criterion", r: 0...1, c: 0...0),
                    cell("Financial Capacity", r: 0...0, c: 1...2),
                ],
                [
                    cell("Annual Turnover", r: 1...1, c: 1...1),
                    cell("Net Worth", r: 1...1, c: 2...2),
                ],
                [
                    cell("F1", r: 2...2, c: 0...0),
                    cell("EUR 600,000", r: 2...2, c: 1...1),
                    cell("EUR 200,000", r: 2...2, c: 2...2),
                ],
            ],
            headerRowIndices: [0, 1]
        )

        let serialized = serializer.serialize(table)

        #expect(serialized.rows.count == 1)
        #expect(serialized.rows[0].rowIndex == 2)
        #expect(
            serialized.rows[0].text == """
            Criterion: F1
            Financial Capacity > Annual Turnover: EUR 600,000
            Financial Capacity > Net Worth: EUR 200,000
            """
        )
    }

    @Test("Vertically merged data cell propagates its value to covered rows")
    func verticallyMergedDataCell() {
        let table = DocumentTable(
            rows: [
                [
                    cell("Lot", r: 0...0, c: 0...0),
                    cell("Requirement", r: 0...0, c: 1...1),
                ],
                [
                    cell("Lot 1", r: 1...2, c: 0...0),
                    cell("Minimum 2 buses (excl. subcontractors)", r: 1...1, c: 1...1),
                ],
                [
                    cell("24/7 emergency hotline", r: 2...2, c: 1...1),
                ],
            ],
            headerRowIndices: [0]
        )

        let serialized = serializer.serialize(table)

        #expect(serialized.rows.count == 2)
        #expect(
            serialized.rows[0].text == """
            Lot: Lot 1
            Requirement: Minimum 2 buses (excl. subcontractors)
            """
        )
        #expect(
            serialized.rows[1].text == """
            Lot: Lot 1
            Requirement: 24/7 emergency hotline
            """
        )
    }

    @Test("Empty cell does not shift subsequent column labels or invent values")
    func emptyCellPreservesAlignment() {
        let table = DocumentTable(
            rows: [
                [
                    cell("Criterion", r: 0...0, c: 0...0),
                    cell("Minimum requirement", r: 0...0, c: 1...1),
                    cell("Evidence", r: 0...0, c: 2...2),
                ],
                [
                    cell("F1", r: 1...1, c: 0...0),
                    cell("", r: 1...1, c: 1...1),
                    cell("Audited statements", r: 1...1, c: 2...2),
                ],
            ],
            headerRowIndices: [0]
        )

        let serialized = serializer.serialize(table)

        #expect(serialized.rows.count == 1)
        #expect(
            serialized.rows[0].text == """
            Criterion: F1
            Evidence: Audited statements
            """
        )
    }

    @Test("Table with numeric top row does not invent headers")
    func noConfidentHeader() {
        let table = DocumentTable(
            rows: [
                [
                    cell("2024", r: 0...0, c: 0...0),
                    cell("EUR 500,000", r: 0...0, c: 1...1),
                ],
                [
                    cell("2025", r: 1...1, c: 0...0),
                    cell("EUR 650,000", r: 1...1, c: 1...1),
                ],
            ]
        )

        let serialized = serializer.serialize(table)

        #expect(serialized.headerRowIndices.isEmpty)
        #expect(serialized.rows.count == 2)
        #expect(!serialized.rows[0].hasConfidentHeaders)
        #expect(serialized.rows[0].text == "2024\tEUR 500,000")
    }

    @Test("Extra unlabeled column is preserved visibly instead of truncated")
    func extraUnlabeledColumn() {
        let table = DocumentTable(
            rows: [
                [
                    cell("Criterion", r: 0...0, c: 0...0),
                    cell("", r: 0...0, c: 1...1),
                ],
                [
                    cell("F1", r: 1...1, c: 0...0),
                    cell("Footnote 2 applies", r: 1...1, c: 1...1),
                ],
            ],
            headerRowIndices: [0]
        )

        let serialized = serializer.serialize(table)

        #expect(serialized.rows.count == 1)
        #expect(!serialized.rows[0].hasConfidentHeaders)
        #expect(
            serialized.rows[0].text == """
            Criterion: F1
            Unlabeled: Footnote 2 applies
            """
        )
    }

    // MARK: - Helper

    private func cell(
        _ text: String,
        r: ClosedRange<Int>,
        c: ClosedRange<Int>
    ) -> DocumentTableCell {
        DocumentTableCell(
            text: text,
            rowRange: r,
            columnRange: c
        )
    }
}
