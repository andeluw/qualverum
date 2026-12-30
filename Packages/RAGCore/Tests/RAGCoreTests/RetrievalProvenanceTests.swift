//
//  RetrievalProvenanceTests.swift
//  RAGCore
//
//  Created by Andrew Wallace on 29/12/26.
//

import Testing
@testable import RAGCore

@Suite("RetrievalProvenance")
struct RetrievalProvenanceTests {
    @Test("ExactDenseRetriever and ContextBuilder preserve chunk provenance")
    func retrievalPreservesProvenance() async throws {
        let chunk = DocumentChunk(
            id: "tender.pdf#child-1-2",
            documentID: "tender.pdf",
            text: "3. Financial Capacity\n\nCriterion: F1\nTurnover: EUR 600,000",
            pageNumber: 5,
            sourcePageNumbers: [5, 6],
            sectionPath: ["3. Financial Capacity"],
            parentID: "tender.pdf#parent-1",
            kind: .child,
            tableID: "tender.pdf#table-1",
            tableRowIndex: 1
        )

        let vector = try EmbeddingVector(values: [1, 0, 0])
        let entry = try DenseIndexEntry(chunk: chunk, vector: vector)
        let retriever = try ExactDenseRetriever(entries: [entry])

        let results = try await retriever.retrieve(query: vector, topK: 1)

        try #require(results.count == 1)
        #expect(results[0].chunk.sourcePageNumbers == [5, 6])
        #expect(results[0].chunk.tableID == "tender.pdf#table-1")
        #expect(results[0].chunk.tableRowIndex == 1)
        #expect(results[0].chunk.parentID == "tender.pdf#parent-1")

        let context = ContextBuilder().build(from: results)

        #expect(context.text.contains("Document: tender.pdf"))
        #expect(context.text.contains("Page: 5"))
        #expect(context.text.contains("Section: 3. Financial Capacity"))
        #expect(context.text.contains("Criterion: F1"))
    }
}
