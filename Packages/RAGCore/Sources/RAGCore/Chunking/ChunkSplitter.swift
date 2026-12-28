//
//  ChunkSplitter.swift
//  RAGCore
//
//  Created by Andrew Wallace on 02/09/26.
//

import Foundation
import NaturalLanguage

struct SourceTextBlock: Sendable, Equatable {
    let text: String
    let pageNumber: Int
    let sectionPath: [String]
}

struct SplitChunk: Sendable, Equatable {
    let text: String
    let sourcePageNumbers: [Int]
    let sectionPath: [String]
}

struct ChunkSplitter: Sendable {
    let maxWords: Int

    init(maxWords: Int) {
        self.maxWords = maxWords
    }

    func split(_ blocks: [SourceTextBlock]) -> [SplitChunk] {
        var chunks: [SplitChunk] = []

        var currentParagraphs: [String] = []
        var currentPages: Set<Int> = []
        var currentSectionPath: [String] = []
        var currentWordCount = 0

        func flushCurrent() {
            guard !currentParagraphs.isEmpty else {
                return
            }

            chunks.append(
                SplitChunk(
                    text: currentParagraphs.joined(separator: "\n\n"),
                    sourcePageNumbers: DocumentChunk.normalizedPageNumbers(
                        Array(currentPages)
                    ),
                    sectionPath: currentSectionPath
                )
            )

            currentParagraphs = []
            currentPages = []
            currentSectionPath = []
            currentWordCount = 0
        }

        for block in blocks {
            let paragraphs = block.text
                .components(separatedBy: "\n\n")
                .map {
                    $0.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                .filter {
                    !$0.isEmpty
                }

            for paragraph in paragraphs {
                if !currentParagraphs.isEmpty,
                    block.sectionPath != currentSectionPath
                {
                    flushCurrent()
                }

                let paragraphWordCount = wordCount(paragraph)

                if paragraphWordCount > maxWords {
                    flushCurrent()

                    let pages = DocumentChunk.normalizedPageNumbers([
                        block.pageNumber
                    ])

                    for piece in splitOversized(paragraph) {
                        chunks.append(
                            SplitChunk(
                                text: piece,
                                sourcePageNumbers: pages,
                                sectionPath: block.sectionPath
                            )
                        )
                    }

                    continue
                }

                if !currentParagraphs.isEmpty,
                    currentWordCount + paragraphWordCount > maxWords
                {
                    flushCurrent()
                }

                if currentParagraphs.isEmpty {
                    currentSectionPath = block.sectionPath
                }

                currentParagraphs.append(paragraph)
                currentPages.insert(block.pageNumber)
                currentWordCount += paragraphWordCount
            }
        }

        flushCurrent()

        return chunks
    }

    private func splitOversized(_ text: String) -> [String] {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text

        var sentences: [String] = []

        tokenizer.enumerateTokens(
            in: text.startIndex..<text.endIndex
        ) { range, _ in
            let sentence = text[range]
                .trimmingCharacters(in: .whitespacesAndNewlines)

            if !sentence.isEmpty {
                sentences.append(sentence)
            }

            return true
        }

        var chunks: [String] = []
        var current: [String] = []
        var currentWordCount = 0

        for sentence in sentences {
            let sentenceWordCount = wordCount(sentence)

            if sentenceWordCount > maxWords {
                if !current.isEmpty {
                    chunks.append(
                        current.joined(separator: " ")
                    )

                    current = []
                    currentWordCount = 0
                }

                chunks.append(
                    contentsOf: splitWords(sentence)
                )

                continue
            }

            if currentWordCount + sentenceWordCount > maxWords {
                chunks.append(
                    current.joined(separator: " ")
                )

                current = []
                currentWordCount = 0
            }

            current.append(sentence)
            currentWordCount += sentenceWordCount
        }

        if !current.isEmpty {
            chunks.append(
                current.joined(separator: " ")
            )
        }

        return chunks
    }

    private func splitWords(_ text: String) -> [String] {
        let words = text.split(
            whereSeparator: \.isWhitespace
        )

        return stride(
            from: 0,
            to: words.count,
            by: maxWords
        ).map { start in
            let end = min(
                start + maxWords,
                words.count
            )

            return words[start..<end]
                .map(String.init)
                .joined(separator: " ")
        }
    }

    private func wordCount(_ text: String) -> Int {
        text.split(
            whereSeparator: \.isWhitespace
        ).count
    }
}
