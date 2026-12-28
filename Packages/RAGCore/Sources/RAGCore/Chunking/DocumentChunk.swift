//
//  DocumentChunk.swift
//  RAGCore
//
//  Created by Andrew Wallace on 02/09/26.
//

public enum DocumentChunkKind: Sendable, Equatable {
    case parent
    case child
}

public struct DocumentChunk: Sendable, Equatable {
    public let id: String
    public let documentID: String
    public let text: String

    // Compatibility/display value: first contributing source page.
    public let pageNumber: Int

    // Authoritative provenance: unique, ascending positive source pages.
    public let sourcePageNumbers: [Int]

    public let sectionPath: [String]
    public let parentID: String?
    public let kind: DocumentChunkKind

    // Page-local table provenance (nil for prose chunks).
    public let tableID: String?
    public let tableRowIndex: Int?

    public init(
        id: String,
        documentID: String,
        text: String,
        pageNumber: Int,
        sourcePageNumbers: [Int]? = nil,
        sectionPath: [String] = [],
        parentID: String? = nil,
        kind: DocumentChunkKind = .child,
        tableID: String? = nil,
        tableRowIndex: Int? = nil
    ) {
        let candidatePages =
            if let sourcePageNumbers, !sourcePageNumbers.isEmpty {
                sourcePageNumbers
            } else {
                [pageNumber]
            }

        let normalized = Self.normalizedPageNumbers(candidatePages)

        self.id = id
        self.documentID = documentID
        self.text = text
        self.pageNumber = normalized.first ?? pageNumber
        self.sourcePageNumbers = normalized
        self.sectionPath = sectionPath
        self.parentID = parentID
        self.kind = kind
        self.tableID = tableID
        self.tableRowIndex = tableRowIndex
    }

    public static func normalizedPageNumbers(
        _ pages: [Int]
    ) -> [Int] {
        Array(Set(pages.filter { $0 > 0 })).sorted()
    }
}
