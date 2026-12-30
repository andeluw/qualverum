//
//  StructureHierarchyResolverTests.swift
//  RAGCore
//
//  Created by Andrew Wallace on 28/12/26.
//

import Testing
@testable import RAGCore

@Suite("StructureHierarchyResolver")
struct StructureHierarchyResolverTests {
    private let resolver = StructureHierarchyResolver()

    @Test("Sibling criteria under Level-1 section stay siblings")
    func siblingCriteriaUnderLevelOne() {
        let document = makeDocument(pages: [
            (1, [
                .paragraph("3. Financial Capacity"),
                .paragraph("Criterion F1"),
                .paragraph("Turnover must exceed EUR 600,000."),
                .paragraph("Criterion F2"),
                .paragraph("Net worth must be positive."),
                .paragraph("Criterion F3"),
                .paragraph("Insurance cover required."),
            ])
        ])

        let resolved = resolver.resolve(document)

        let bodyPaths = resolved.blocks
            .filter { $0.kind == .paragraph }
            .map(\.sectionPath)

        #expect(bodyPaths == [
            ["3. Financial Capacity", "Criterion F1"],
            ["3. Financial Capacity", "Criterion F2"],
            ["3. Financial Capacity", "Criterion F3"],
        ])
    }

    @Test("Sibling criteria under Level-2 subsection do not clobber Level-2 parent")
    func siblingCriteriaUnderLevelTwo() {
        let document = makeDocument(pages: [
            (1, [
                .paragraph("3. Selection Criteria"),
                .paragraph("3.2 Financial Capacity"),
                .paragraph("Criterion F1: Annual Turnover"),
                .paragraph("Submit audited accounts."),
                .paragraph("Criterion F2: Liability Insurance"),
                .paragraph("Submit certificate."),
                .paragraph("3.3 Technical Capacity"),
                .paragraph("Provide three references."),
            ])
        ])

        let resolved = resolver.resolve(document)

        let bodyPaths = resolved.blocks
            .filter { $0.kind == .paragraph }
            .map(\.sectionPath)

        #expect(bodyPaths == [
            ["3. Selection Criteria", "3.2 Financial Capacity", "Criterion F1: Annual Turnover"],
            ["3. Selection Criteria", "3.2 Financial Capacity", "Criterion F2: Liability Insurance"],
            ["3. Selection Criteria", "3.3 Technical Capacity"],
        ])
    }

    @Test("Skipped heading levels keep 1.1.1 and 1.1.2 as siblings")
    func skippedHeadingLevels() {
        let document = makeDocument(pages: [
            (1, [
                .paragraph("1. Introduction"),
                .paragraph("1.1.1 Financial Requirements"),
                .paragraph("First requirement body."),
                .paragraph("1.1.2 Annual Turnover"),
                .paragraph("Second requirement body."),
            ])
        ])

        let resolved = resolver.resolve(document)

        let bodyPaths = resolved.blocks
            .filter { $0.kind == .paragraph }
            .map(\.sectionPath)

        #expect(bodyPaths == [
            ["1. Introduction", "1.1.1 Financial Requirements"],
            ["1. Introduction", "1.1.2 Annual Turnover"],
        ])
    }

    @Test("Top-level heading resets previous subsection and criterion path")
    func topLevelResetsPreviousPath() {
        let document = makeDocument(pages: [
            (1, [
                .paragraph("3. Financial Capacity"),
                .paragraph("3.1 Turnover"),
                .paragraph("Criterion F1"),
                .paragraph("Body under F1."),
                .paragraph("4. Technical Capacity"),
                .paragraph("Body under 4."),
            ])
        ])

        let resolved = resolver.resolve(document)

        let bodyPaths = resolved.blocks
            .filter { $0.kind == .paragraph }
            .map(\.sectionPath)

        #expect(bodyPaths == [
            ["3. Financial Capacity", "3.1 Turnover", "Criterion F1"],
            ["4. Technical Capacity"],
        ])
    }

    @Test("Section context persists across page boundaries")
    func crossPageContinuity() {
        let document = makeDocument(pages: [
            (5, [
                .paragraph("3. Financial Capacity"),
                .paragraph("Paragraph on page five."),
            ]),
            (6, [
                .paragraph("Paragraph continuing on page six."),
            ]),
        ])

        let resolved = resolver.resolve(document)

        let bodyPaths = resolved.blocks
            .filter { $0.kind == .paragraph }
            .map(\.sectionPath)

        #expect(bodyPaths == [
            ["3. Financial Capacity"],
            ["3. Financial Capacity"],
        ])
    }

    @Test("Annex nests numbered sections and resets on next Annex")
    func annexNesting() {
        let document = makeDocument(pages: [
            (1, [
                .paragraph("Annex A"),
                .paragraph("3. Financial Capacity"),
                .paragraph("Criterion F1"),
                .paragraph("Evidence inside Annex A."),
                .paragraph("Annex B"),
                .paragraph("Evidence inside Annex B."),
            ])
        ])

        let resolved = resolver.resolve(document)

        let bodyPaths = resolved.blocks
            .filter { $0.kind == .paragraph }
            .map(\.sectionPath)

        #expect(bodyPaths == [
            ["Annex A", "3. Financial Capacity", "Criterion F1"],
            ["Annex B"],
        ])
    }

    @Test("Standalone numbers, criterion prose, uppercase NOTE, and list markers are not headings")
    func classificationSafeguards() {
        let document = makeDocument(pages: [
            (1, [
                .paragraph("Annex A"),
                .paragraph("3. Financial Capacity"),
                .paragraph("Criterion F1"),
                .paragraph("2026"),
                .paragraph("Criterion F1 requires the tenderer to prove EUR 600,000 turnover."),
                .paragraph("NOTE"),
                .paragraph("(a) Audited balance sheets for the last three years."),
                .paragraph("1. Tenderers must submit signed statements before the deadline."),
            ])
        ])

        let resolved = resolver.resolve(document)
        let nonHeadings = resolved.blocks.filter {
            if case .heading = $0.kind { return false }
            return true
        }

        #expect(nonHeadings.count == 5)
        for block in nonHeadings {
            #expect(block.sectionPath == ["Annex A", "3. Financial Capacity", "Criterion F1"])
        }
        #expect(nonHeadings[3].kind == .listItem)
    }

    // MARK: - Helper

    private func makeDocument(
        pages: [(Int, [DocumentBlockContent])]
    ) -> ParsedDocument {
        ParsedDocument(
            id: "tender.pdf",
            title: "Tender",
            pages: pages.map { pageNumber, contents in
                ParsedPage(
                    number: pageNumber,
                    rawText: "",
                    blocks: contents.map {
                        DocumentBlock(
                            pageNumber: pageNumber,
                            content: $0
                        )
                    }
                )
            }
        )
    }
}
