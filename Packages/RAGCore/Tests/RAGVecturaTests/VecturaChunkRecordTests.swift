//
//  VecturaChunkRecordTests.swift
//  RAGCore
//
//  Created by Andrew Wallace on 29/12/26.
//

import Foundation
import Testing
@testable import RAGCore
@testable import RAGVectura

@Suite("VecturaChunkRecord")
struct VecturaChunkRecordTests {
    @Test("Manifest round-trips sourcePageNumbers and table provenance")
    func roundTripProvenance() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appending(path: "RAGVecturaTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = VecturaManifestStore(directoryURL: tempDir)

        let parent = DocumentChunk(
            id: "doc#parent-1",
            documentID: "doc-uuid",
            text: "3. Financial Capacity\n\nFull table",
            pageNumber: 4,
            sourcePageNumbers: [4],
            sectionPath: ["3. Financial Capacity"],
            parentID: nil,
            kind: .parent,
            tableID: "doc#table-1",
            tableRowIndex: nil
        )

        let child = DocumentChunk(
            id: "doc#child-1-2",
            documentID: "doc-uuid",
            text: "3. Financial Capacity\n\nCriterion: F1",
            pageNumber: 5,
            sourcePageNumbers: [5, 6],
            sectionPath: ["3. Financial Capacity"],
            parentID: "doc#parent-1",
            kind: .child,
            tableID: "doc#table-1",
            tableRowIndex: 1
        )

        let vecturaID = UUID()
        let manifest = VecturaManifest(
            version: 1,
            chunks: [
                VecturaChunkRecord(
                    vecturaID: nil,
                    ownerDocumentID: "owner-1",
                    chunk: parent
                ),
                VecturaChunkRecord(
                    vecturaID: vecturaID,
                    ownerDocumentID: "owner-1",
                    chunk: child
                ),
            ]
        )

        try await store.save(manifest, namespaceID: "tender-1")
        let loaded = try await store.load(namespaceID: "tender-1")

        try #require(loaded.chunks.count == 2)

        let restoredParent = loaded.chunks[0].makeChunk()
        #expect(restoredParent.kind == .parent)
        #expect(restoredParent.sourcePageNumbers == [4])
        #expect(restoredParent.tableID == "doc#table-1")
        #expect(restoredParent.tableRowIndex == nil)

        let restoredChild = loaded.chunks[1].makeChunk()
        #expect(restoredChild.kind == .child)
        #expect(restoredChild.parentID == "doc#parent-1")
        #expect(restoredChild.pageNumber == 5)
        #expect(restoredChild.sourcePageNumbers == [5, 6])
        #expect(restoredChild.tableID == "doc#table-1")
        #expect(restoredChild.tableRowIndex == 1)
    }

    @Test("Legacy v1 manifest without provenance fields still decodes")
    func decodesLegacyManifest() throws {
        let legacyJSON = """
        {
          "version": 1,
          "chunks": [
            {
              "vecturaID": "11111111-1111-1111-1111-111111111111",
              "ownerDocumentID": "owner-1",
              "chunkID": "doc#child-1-1",
              "documentID": "doc-uuid",
              "text": "Legacy chunk text",
              "pageNumber": 7,
              "sectionPath": ["3. Financial Capacity"],
              "parentID": "doc#parent-1",
              "kind": "child"
            }
          ]
        }
        """

        let data = Data(legacyJSON.utf8)
        let manifest = try JSONDecoder().decode(VecturaManifest.self, from: data)

        try #require(manifest.chunks.count == 1)

        let chunk = manifest.chunks[0].makeChunk()
        #expect(chunk.pageNumber == 7)
        #expect(chunk.sourcePageNumbers == [7])
        #expect(chunk.tableID == nil)
        #expect(chunk.tableRowIndex == nil)
        #expect(chunk.parentID == "doc#parent-1")
    }
}
