//
//  StructureAwareChunker.swift
//  RAGCore
//
//  Created by Andrew Wallace on 02/09/26.
//

import Foundation

public struct StructureAwareChunker: ChunkingStrategy {
    private let resolver: StructureHierarchyResolver
    private let splitter: ChunkSplitter
    private let tableSerializer: DocumentTableSerializer

    public init(maxWords: Int = 180) {
        resolver = StructureHierarchyResolver()
        splitter = ChunkSplitter(maxWords: maxWords)
        tableSerializer = DocumentTableSerializer()
    }

    public func chunk(_ document: ParsedDocument) -> [DocumentChunk] {
        let resolved = resolver.resolve(document)

        var chunks: [DocumentChunk] = []
        var currentBlocks: [ResolvedBlock] = []
        var currentPath: [String] = []
        var unitIndex = 0
        var tableIndex = 0

        func flushCurrentUnit() {
            guard !currentBlocks.isEmpty else {
                return
            }

            let sourceBlocks = currentBlocks.compactMap {
                block -> SourceTextBlock? in
                let trimmed = block.text.trimmingCharacters(in: .whitespacesAndNewlines)

                guard !trimmed.isEmpty else {
                    return nil
                }
                
                return SourceTextBlock(
                    text: trimmed, pageNumber: block.pageNumber, sectionPath: block.sectionPath
                )
            }
            
            guard !sourceBlocks.isEmpty else {
                currentBlocks = []
                return
            }

            unitIndex += 1

            appendTextChunks(
                documentID: document.id,
                sourceBlocks: sourceBlocks,
                path: currentPath,
                unitIndex: unitIndex,
                to: &chunks
            )

            currentBlocks = []
        }

        for block in resolved.blocks {
            switch block.kind {
            case .heading:
                flushCurrentUnit()
                currentPath = block.sectionPath

            case .table:
                flushCurrentUnit()

                unitIndex += 1
                tableIndex += 1

                appendTableChunks(
                    documentID: document.id,
                    block: block,
                    unitIndex: unitIndex,
                    tableIndex: tableIndex,
                    to: &chunks
                )

                currentPath = block.sectionPath

            case .paragraph, .listItem, .text:
                if currentBlocks.isEmpty {
                    currentPath = block.sectionPath
                }

                currentBlocks.append(block)
            }
        }

        flushCurrentUnit()

        return chunks
    }

    // MARK: - Text Chunks

    private func appendTextChunks(
        documentID: String,
        sourceBlocks: [SourceTextBlock],
        path: [String],
        unitIndex: Int,
        to chunks: inout [DocumentChunk]
    ) {
        let parentID = "\(documentID)#parent-\(unitIndex)"

        let parentPages = DocumentChunk.normalizedPageNumbers(sourceBlocks.map(\.pageNumber))
        
        let firstPage = parentPages.first ?? sourceBlocks[0].pageNumber
        
        let body = sourceBlocks
            .map(\.text)
            .joined(separator: "\n\n")
        
        chunks.append(
            DocumentChunk(
                id: parentID,
                documentID: documentID,
                text: contextualizedText(
                    path: path,
                    body: body
                ),
                pageNumber: firstPage,
                sourcePageNumbers: parentPages,
                sectionPath: path,
                kind: .parent
            )
        )

        let pieces = splitter.split(sourceBlocks)

        for (index, piece) in pieces.enumerated() {
            let childPage = piece.sourcePageNumbers.first ?? firstPage
            
            chunks.append(
                DocumentChunk(
                    id: "\(documentID)#child-\(unitIndex)-\(index + 1)",
                    documentID: documentID,
                    text: contextualizedText(
                        path: piece.sectionPath,
                        body: piece.text
                    ),
                    pageNumber: childPage,
                    sourcePageNumbers: piece.sourcePageNumbers,
                    sectionPath: piece.sectionPath,
                    parentID: parentID,
                    kind: .child
                )
            )
        }
    }

    // MARK: - Table Chunks

    private func appendTableChunks(
        documentID: String,
        block: ResolvedBlock,
        unitIndex: Int,
        tableIndex: Int,
        to chunks: inout [DocumentChunk]
    ) {
        guard case .table(let table) = block.content else {
            return
        }
        
        let serialized = tableSerializer.serialize(table)

        guard !serialized.parentText.isEmpty else {
            return
        }
        
        let parentID = "\(documentID)#parent-\(unitIndex)"
        let tableID = "\(documentID)#table-\(tableIndex)"
        let pages = [block.pageNumber]

        chunks.append(
            DocumentChunk(
                id: parentID,
                documentID: documentID,
                text: contextualizedText(
                    path: block.sectionPath,
                    body: serialized.parentText
                ),
                pageNumber: block.pageNumber,
                sourcePageNumbers: pages,
                sectionPath: block.sectionPath,
                kind: .parent,
                tableID: tableID,
                tableRowIndex: nil
            )
        )

        for row in serialized.rows {
            chunks.append(
                DocumentChunk(
                    id: "\(documentID)#child-\(unitIndex)-\(row.rowIndex + 1)",
                    documentID: documentID,
                    text: contextualizedText(
                        path: block.sectionPath,
                        body: row.text
                    ),
                    pageNumber: block.pageNumber,
                    sourcePageNumbers: pages,
                    sectionPath: block.sectionPath,
                    parentID: parentID,
                    kind: .child,
                    tableID: tableID,
                    tableRowIndex: row.rowIndex
                )
            )
        }
    }

    // MARK: - Context

    private func contextualizedText(
        path: [String],
        body: String
    ) -> String {
        guard !path.isEmpty else {
            return body
        }

        return """
            \(path.joined(separator: " > "))

            \(body)
            """
    }
}
