//
//  StructureAwareChunkerTests.swift
//  RAGCore
//
//  Created by Andrew Wallace on 29/12/26.
//

import Testing
@testable import RAGCore

@Suite("StructureAwareChunker")
struct StructureAwareChunkerTests {
    @Test("Multi-page section records union on parent and exact pages on each child")
    func multiPageTextProvenance() throws {
        let chunker = StructureAwareChunker(maxWords: 12)

        let paraA = words("alpha", count: 8)
        let paraB = words("bravo", count: 6)
        let paraC = words("charlie", count: 5)
        let paraD = words("delta", count: 8)

        let document = ParsedDocument(
            id: "tender.pdf",
            title: "Tender",
            pages: [
                ParsedPage(
                    number: 5,
                    rawText: "",
                    blocks: [
                        DocumentBlock(pageNumber: 5, content: .paragraph("3. Financial Capacity")),
                        DocumentBlock(pageNumber: 5, content: .paragraph(paraA)),
                        DocumentBlock(pageNumber: 5, content: .paragraph(paraB)),
                    ]
                ),
                ParsedPage(
                    number: 6,
                    rawText: "",
                    blocks: [
                        DocumentBlock(pageNumber: 6, content: .paragraph(paraC)),
                        DocumentBlock(pageNumber: 6, content: .paragraph(paraD)),
                    ]
                ),
            ]
        )

        let chunks = chunker.chunk(document)
        let parents = chunks.filter { $0.kind == .parent }
        let children = chunks.filter { $0.kind == .child }

        try #require(parents.count == 1)
        #expect(parents[0].pageNumber == 5)
        #expect(parents[0].sourcePageNumbers == [5, 6])

        try #require(children.count == 3)

        // Child 1: paraA only (page 5)
        #expect(children[0].pageNumber == 5)
        #expect(children[0].sourcePageNumbers == [5])
        #expect(children[0].parentID == parents[0].id)

        // Child 2: paraB (p5) + paraC (p6)
        #expect(children[1].pageNumber == 5)
        #expect(children[1].sourcePageNumbers == [5, 6])
        #expect(children[1].parentID == parents[0].id)

        // Child 3: paraD only (page 6)
        #expect(children[2].pageNumber == 6)
        #expect(children[2].sourcePageNumbers == [6])
        #expect(children[2].parentID == parents[0].id)
    }

    @Test("Oversized paragraph retains its source page on every split piece")
    func oversizedParagraphRetainsPage() throws {
        let chunker = StructureAwareChunker(maxWords: 5)
        let longParagraph = words("token", count: 13)

        let document = ParsedDocument(
            id: "tender.pdf",
            title: "Tender",
            pages: [
                ParsedPage(
                    number: 9,
                    rawText: "",
                    blocks: [
                        DocumentBlock(pageNumber: 9, content: .paragraph("2. Scope")),
                        DocumentBlock(pageNumber: 9, content: .paragraph(longParagraph)),
                    ]
                )
            ]
        )

        let children = chunker.chunk(document).filter { $0.kind == .child }

        try #require(children.count == 3)
        for child in children {
            #expect(child.pageNumber == 9)
            #expect(child.sourcePageNumbers == [9])
            #expect(child.sectionPath == ["2. Scope"])
        }
    }

    @Test("Page-local table emits column-labeled children with tableID and tableRowIndex")
    func pageLocalTableProvenance() throws {
        let chunker = StructureAwareChunker(maxWords: 180)

        let table = DocumentTable(
            rows: [
                [
                    DocumentTableCell(text: "Criterion", rowRange: 0...0, columnRange: 0...0),
                    DocumentTableCell(text: "Requirement", rowRange: 0...0, columnRange: 1...1),
                ],
                [
                    DocumentTableCell(text: "F1", rowRange: 1...1, columnRange: 0...0),
                    DocumentTableCell(text: "EUR 600,000", rowRange: 1...1, columnRange: 1...1),
                ],
            ],
            headerRowIndices: [0]
        )

        let document = ParsedDocument(
            id: "tender.pdf",
            title: "Tender",
            pages: [
                ParsedPage(
                    number: 4,
                    rawText: "",
                    blocks: [
                        DocumentBlock(pageNumber: 4, content: .paragraph("3. Financial Capacity")),
                        DocumentBlock(pageNumber: 4, content: .table(table)),
                    ]
                )
            ]
        )

        let chunks = chunker.chunk(document)
        let parents = chunks.filter { $0.kind == .parent }
        let children = chunks.filter { $0.kind == .child }

        try #require(parents.count == 1)
        #expect(parents[0].pageNumber == 4)
        #expect(parents[0].sourcePageNumbers == [4])
        #expect(parents[0].tableID == "tender.pdf#table-1")
        #expect(parents[0].tableRowIndex == nil)

        try #require(children.count == 1)
        #expect(children[0].pageNumber == 4)
        #expect(children[0].sourcePageNumbers == [4])
        #expect(children[0].parentID == parents[0].id)
        #expect(children[0].tableID == "tender.pdf#table-1")
        #expect(children[0].tableRowIndex == 1)
        #expect(children[0].text.contains("Criterion: F1"))
        #expect(children[0].text.contains("Requirement: EUR 600,000"))
    }

    @Test("Multiple sections do not leak text between parents")
    func multipleSectionsIsolated() throws {
        let chunker = StructureAwareChunker(maxWords: 180)

        let document = ParsedDocument(
            id: "tender.pdf",
            title: "Tender",
            pages: [
                ParsedPage(
                    number: 1,
                    rawText: "",
                    blocks: [
                        DocumentBlock(pageNumber: 1, content: .paragraph("1. Eligibility")),
                        DocumentBlock(pageNumber: 1, content: .paragraph("Eligibility text.")),
                        DocumentBlock(pageNumber: 1, content: .paragraph("2. Award Criteria")),
                        DocumentBlock(pageNumber: 1, content: .paragraph("Award text.")),
                    ]
                )
            ]
        )

        let parents = chunker.chunk(document).filter { $0.kind == .parent }

        try #require(parents.count == 2)
        #expect(parents[0].sectionPath == ["1. Eligibility"])
        #expect(!parents[0].text.contains("Award text."))
        #expect(parents[1].sectionPath == ["2. Award Criteria"])
        #expect(!parents[1].text.contains("Eligibility text."))
    }

    // MARK: - Helper

    private func words(_ prefix: String, count: Int) -> String {
        (1...count).map { "\(prefix)\($0)" }.joined(separator: " ")
    }
}
