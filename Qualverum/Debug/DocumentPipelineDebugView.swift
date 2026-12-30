//
//  DocumentPipelineDebugView.swift
//  Qualverum
//
//  Created by Andrew Wallace on 03/09/26.
//

#if DEBUG

import AppKit
import PDFKit
import RAGCore
import SwiftUI
import UniformTypeIdentifiers

struct DocumentPipelineDebugView: View {
    @State private var document: ParsedDocument?
    @State private var resolvedDocument: ResolvedDocument?
    @State private var chunks: [DocumentChunk] = []

    @State private var pdfURL: URL?
    @State private var renderedImage: CGImage?

    @State private var selectedPageNumber: Int?
    @State private var showIntermediateStages = false

    @State private var isImporting = false
    @State private var isParsing = false
    @State private var errorMessage: String?

    private let parseRenderScale: CGFloat = 1.0
    private let previewRenderScale: CGFloat = 2.0
    private let maxWords = 180

    private var selectedPage: ParsedPage? {
        guard let document else {
            return nil
        }

        guard let selectedPageNumber else {
            return document.pages.first
        }

        return document.pages.first {
            $0.number == selectedPageNumber
        }
    }

    private var currentPageIndex: Int? {
        guard
            let document,
            let page = selectedPage
        else {
            return nil
        }

        return document.pages.firstIndex {
            $0.number == page.number
        }
    }

    private var canGoPreviousPage: Bool {
        guard let currentPageIndex else {
            return false
        }

        return currentPageIndex > 0
    }

    private var canGoNextPage: Bool {
        guard
            let document,
            let currentPageIndex
        else {
            return false
        }

        return currentPageIndex < document.pages.count - 1
    }

    var body: some View {
        detail
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .windowBackgroundColor))
            .navigationTitle(
                document?.title ?? "Document Pipeline"
            )
            .toolbar {
                if let document, let page = selectedPage {
                    ToolbarItemGroup(placement: .navigation) {
                        Button {
                            stepPage(by: -1)
                        } label: {
                            Label("Previous Page", systemImage: "chevron.left")
                        }
                        .disabled(!canGoPreviousPage)

                        Picker(
                            "Page",
                            selection: Binding(
                                get: { page.number },
                                set: { selectedPageNumber = $0 }
                            )
                        ) {
                            ForEach(document.pages, id: \.number) { item in
                                Text("Page \(item.number) of \(document.pages.count)")
                                    .tag(item.number)
                            }
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()
                        .fixedSize()

                        Button {
                            stepPage(by: 1)
                        } label: {
                            Label("Next Page", systemImage: "chevron.right")
                        }
                        .disabled(!canGoNextPage)
                    }
                }

                ToolbarItem(placement: .primaryAction) {
                    Button {
                        isImporting = true
                    } label: {
                        Label(
                            "Choose PDF",
                            systemImage: "doc.badge.plus"
                        )
                    }
                }

                if let page = selectedPage {
                    ToolbarItem {
                        Button {
                            copyDebugOutput(for: page)
                        } label: {
                            Label(
                                "Copy Debug",
                                systemImage: "doc.on.clipboard"
                            )
                        }
                    }
                }
            }
            .fileImporter(
                isPresented: $isImporting,
                allowedContentTypes: [.pdf],
                allowsMultipleSelection: false
            ) { result in
                handleImport(result)
            }
            .onChange(of: selectedPageNumber) {
                updateRenderedPage()
            }
    }

    // MARK: - Detail

    @ViewBuilder
    private var detail: some View {
        if isParsing {
            ProgressView("Parsing document…")
                .frame(
                    maxWidth: .infinity,
                    maxHeight: .infinity
                )

        } else if let errorMessage {
            ContentUnavailableView(
                "Parsing Failed",
                systemImage: "exclamationmark.triangle",
                description: Text(errorMessage)
            )

        } else if let page = selectedPage {
            pageInspector(page)

        } else {
            ContentUnavailableView(
                "No PDF Selected",
                systemImage: "doc.text.magnifyingglass",
                description: Text(
                    "Choose a PDF to inspect the document pipeline."
                )
            )
        }
    }

    // MARK: - Side-by-Side Inspector

    private func pageInspector(
        _ page: ParsedPage
    ) -> some View {
        GeometryReader { geometry in
            let leftWidth = max(
                400,
                min(geometry.size.width * 0.44, 560)
            )

            HStack(spacing: 0) {
                originalPDFPane(page)
                    .frame(width: leftWidth)
                    .frame(maxHeight: .infinity)

                Divider()

                extractedChunksPane(page)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    // MARK: - Left: Original PDF

    private func originalPDFPane(
        _ page: ParsedPage
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            paneHeader(
                title: "Original PDF",
                trailing: "Page \(page.number)"
            )

            Divider()

            Group {
                if let renderedImage {
                    Image(
                        decorative: renderedImage,
                        scale: previewRenderScale,
                        orientation: .up
                    )
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .background(.white)
                    .clipShape(
                        RoundedRectangle(cornerRadius: 4)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .stroke(
                                Color(nsColor: .separatorColor),
                                lineWidth: 0.5
                            )
                    )
                    .frame(
                        maxWidth: .infinity,
                        maxHeight: .infinity,
                        alignment: .center
                    )
                    .padding(16)
                } else {
                    ContentUnavailableView(
                        "Unable to Render Page",
                        systemImage: "doc.questionmark"
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(Color(nsColor: .underPageBackgroundColor).opacity(0.45))
        }
    }

    // MARK: - Right: Extracted Chunks

    private func extractedChunksPane(
        _ page: ParsedPage
    ) -> some View {
        let pageChunks = chunks.filter {
            $0.sourcePageNumbers.contains(page.number)
        }
        let groups = groupedChunks(from: pageChunks)
        let parentCount = pageChunks.filter { $0.kind == .parent }.count
        let childCount = pageChunks.filter { $0.kind == .child }.count

        return VStack(alignment: .leading, spacing: 0) {
            paneHeader(
                title: "Extracted chunks",
                trailing: chunkSummary(
                    parentCount: parentCount,
                    childCount: childCount
                )
            )

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if groups.isEmpty {
                        Text("No chunks contain text from this page.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    } else {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(
                                Array(groups.enumerated()),
                                id: \.element.id
                            ) { index, group in
                                if index > 0 {
                                    Divider()
                                        .padding(.vertical, 12)
                                }

                                chunkGroupView(group)
                            }
                        }
                    }

                    Divider()
                        .padding(.top, 2)

                    intermediateStagesSection(page)
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func chunkGroupView(
        _ group: ChunkGroup
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let parent = group.parent {
                parentHeader(
                    parent,
                    childCount: group.children.count
                )

                if group.children.isEmpty {
                    Text(displayBody(for: parent))
                        .font(.system(size: 12.5))
                        .lineSpacing(2)
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(
                            Array(group.children.enumerated()),
                            id: \.element.id
                        ) { childIndex, child in
                            childRow(
                                child,
                                childNumber: childIndex + 1,
                                showSectionPath: child.sectionPath != parent.sectionPath
                            )
                        }
                    }
                    .padding(.leading, 12)
                    .overlay(alignment: .leading) {
                        Rectangle()
                            .fill(Color.primary.opacity(0.16))
                            .frame(width: 1.5)
                    }
                }
            } else {
                ForEach(
                    Array(group.children.enumerated()),
                    id: \.element.id
                ) { childIndex, child in
                    childRow(
                        child,
                        childNumber: childIndex + 1,
                        showSectionPath: true
                    )
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func parentHeader(
        _ parent: DocumentChunk,
        childCount: Int
    ) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("Parent \(shortIdentifier(parent.id))")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)

                Spacer(minLength: 8)

                Text(
                    childCount == 1
                        ? "1 child, \(pagesDescription(for: parent))"
                        : "\(childCount) children, \(pagesDescription(for: parent))"
                )
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary.opacity(0.85))
            }

            if !parent.sectionPath.isEmpty {
                Text(
                    parent.sectionPath.joined(separator: " › ")
                )
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            }

            if let origin = originDescription(for: parent) {
                Text("Origin: \(origin)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary.opacity(0.85))
                    .textSelection(.enabled)
            }
        }
    }

    private func childRow(
        _ child: DocumentChunk,
        childNumber: Int,
        showSectionPath: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("Child \(shortIdentifier(child.id))")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary.opacity(0.85))

                Spacer(minLength: 8)

                Text(pagesDescription(for: child))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary.opacity(0.85))
            }

            if showSectionPath, !child.sectionPath.isEmpty {
                Text(
                    child.sectionPath.joined(separator: " › ")
                )
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            }

            if let origin = originDescription(for: child) {
                Text("Origin: \(origin)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary.opacity(0.85))
                    .textSelection(.enabled)
            }

            Text(displayBody(for: child))
                .font(.system(size: 12.5))
                .lineSpacing(2)
                .foregroundStyle(.primary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Intermediate Stages (Disclosure)

    private func intermediateStagesSection(
        _ page: ParsedPage
    ) -> some View {
        DisclosureGroup(
            isExpanded: $showIntermediateStages
        ) {
            VStack(alignment: .leading, spacing: 24) {
                rawTextSection(page)
                Divider()
                visionBlocksSection(page)
                Divider()
                resolvedHierarchySection(page)
            }
            .padding(.top, 14)
        } label: {
            Text("Intermediate extraction stages")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }

    private func rawTextSection(
        _ page: ParsedPage
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            stageHeader(
                title: "PDFKit raw text",
                detail: "\(page.rawText.count) characters"
            )

            Text(
                page.rawText.isEmpty
                    ? "No native text detected."
                    : page.rawText
            )
            .font(.system(.callout, design: .monospaced))
            .foregroundStyle(
                page.rawText.isEmpty
                    ? Color.secondary
                    : Color.primary
            )
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func visionBlocksSection(
        _ page: ParsedPage
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            stageHeader(
                title: "Vision blocks",
                detail: "\(page.blocks.count) blocks"
            )

            if page.blocks.isEmpty {
                Text("No Vision blocks detected.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(
                        Array(page.blocks.enumerated()),
                        id: \.offset
                    ) { index, block in
                        if index > 0 {
                            Divider()
                                .padding(.vertical, 8)
                        }

                        visionBlockView(block, index: index)
                    }
                }
            }
        }
    }

    private func visionBlockView(
        _ block: DocumentBlock,
        index: Int
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(index + 1)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.tertiary)

                Text(blockType(block.content))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)

                Spacer()

                if let bounds = block.bounds {
                    Text(boundsDescription(bounds))
                        .font(.caption.monospaced())
                        .foregroundStyle(.tertiary)
                }
            }

            Text(block.text)
                .font(.callout)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func resolvedHierarchySection(
        _ page: ParsedPage
    ) -> some View {
        let blocks = resolvedBlocks(for: page)

        return VStack(alignment: .leading, spacing: 10) {
            stageHeader(
                title: "Resolved hierarchy",
                detail: "\(blocks.count) blocks"
            )

            if blocks.isEmpty {
                Text("No resolved blocks.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(
                        Array(blocks.enumerated()),
                        id: \.offset
                    ) { index, block in
                        if index > 0 {
                            Divider()
                                .padding(.vertical, 8)
                        }

                        resolvedBlockView(block, index: index)
                    }
                }
            }
        }
    }

    private func resolvedBlockView(
        _ block: ResolvedBlock,
        index: Int
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(index + 1)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.tertiary)

                Text(resolvedKind(block.kind))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)

                Spacer()

                Text(blockType(block.content))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }

            if !block.sectionPath.isEmpty {
                Text(
                    block.sectionPath.joined(separator: " › ")
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            }

            Text(block.text)
                .font(.callout)
                .textSelection(.enabled)
        }
        .padding(.leading, hierarchyIndent(for: block))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func resolvedBlocks(
        for page: ParsedPage
    ) -> [ResolvedBlock] {
        resolvedDocument?.blocks.filter {
            $0.pageNumber == page.number
        } ?? []
    }

    // MARK: - Chunk Grouping & Formatting

    private struct ChunkGroup: Identifiable {
        let id: String
        let parent: DocumentChunk?
        let children: [DocumentChunk]
    }

    private func groupedChunks(
        from pageChunks: [DocumentChunk]
    ) -> [ChunkGroup] {
        var groups: [ChunkGroup] = []
        var parentIndexByID: [String: Int] = [:]

        for chunk in pageChunks {
            switch chunk.kind {
            case .parent:
                parentIndexByID[chunk.id] = groups.count
                groups.append(
                    ChunkGroup(
                        id: chunk.id,
                        parent: chunk,
                        children: []
                    )
                )

            case .child:
                if let parentID = chunk.parentID,
                   let idx = parentIndexByID[parentID]
                {
                    let existing = groups[idx]
                    groups[idx] = ChunkGroup(
                        id: existing.id,
                        parent: existing.parent,
                        children: existing.children + [chunk]
                    )
                } else {
                    groups.append(
                        ChunkGroup(
                            id: chunk.id,
                            parent: nil,
                            children: [chunk]
                        )
                    )
                }
            }
        }

        return groups
    }

    private func displayBody(
        for chunk: DocumentChunk
    ) -> String {
        guard !chunk.sectionPath.isEmpty else {
            return chunk.text
        }

        let prefix = chunk.sectionPath.joined(separator: " > ") + "\n\n"
        if chunk.text.hasPrefix(prefix) {
            return String(chunk.text.dropFirst(prefix.count))
        }

        return chunk.text
    }

    private func pagesDescription(
        for chunk: DocumentChunk
    ) -> String {
        if chunk.sourcePageNumbers.count == 1,
           let page = chunk.sourcePageNumbers.first
        {
            return "Page \(page)"
        }

        let formatted = chunk.sourcePageNumbers
            .map(String.init)
            .joined(separator: ", ")
        return "Pages \(formatted)"
    }

    private func originDescription(
        for chunk: DocumentChunk
    ) -> String? {
        guard let tableID = chunk.tableID else {
            return nil
        }

        let label = "Table \(shortIdentifier(tableID).replacingOccurrences(of: "table-", with: ""))"

        if let rowIndex = chunk.tableRowIndex {
            return "\(label), row \(rowIndex + 1)"
        }

        return label
    }

    private func shortIdentifier(
        _ id: String
    ) -> String {
        if let hashIndex = id.lastIndex(of: "#") {
            let suffix = id[id.index(after: hashIndex)...]
            if suffix.hasPrefix("parent-") {
                return String(suffix.dropFirst("parent-".count))
            }
            if suffix.hasPrefix("child-") {
                return String(suffix.dropFirst("child-".count))
            }
            return String(suffix)
        }

        return id
    }

    private func chunkSummary(
        parentCount: Int,
        childCount: Int
    ) -> String {
        let parentLabel = parentCount == 1 ? "1 parent" : "\(parentCount) parents"
        let childLabel = childCount == 1 ? "1 child" : "\(childCount) children"
        return "\(parentLabel), \(childLabel)"
    }

    // MARK: - Debug Output

    private func copyDebugOutput(
        for page: ParsedPage
    ) {
        let output = debugOutput(for: page)

        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(
            output,
            forType: .string
        )

        print(output)
    }

    private func debugOutput(
        for page: ParsedPage
    ) -> String {
        var output: [String] = []

        output.append(
            """
            ========================================
            Document Pipeline Debug
            ========================================

            Document ID: \(document?.id ?? "[Unknown]")
            Title: \(document?.title ?? "[Unknown]")
            Page: \(page.number)
            """
        )

        output.append(
            """
            ========================================
            PDFKit Raw Text
            ========================================

            \(page.rawText.isEmpty ? "[Empty]" : page.rawText)
            """
        )

        output.append(
            """
            ========================================
            Vision Blocks
            ========================================
            """
        )

        if page.blocks.isEmpty {
            output.append("[No Vision blocks]")
        } else {
            for (index, block) in page.blocks.enumerated() {
                var lines: [String] = []
                lines.append("[\(index + 1)] \(blockType(block.content))")

                if let bounds = block.bounds {
                    lines.append("Bounds: \(boundsDescription(bounds))")
                }

                lines.append(
                    """
                    Text:
                    \(block.text)
                    """
                )

                output.append(lines.joined(separator: "\n"))
            }
        }

        output.append(
            """
            ========================================
            Resolved Hierarchy
            ========================================
            """
        )

        let pageResolvedBlocks = resolvedBlocks(for: page)

        if pageResolvedBlocks.isEmpty {
            output.append("[No resolved blocks]")
        } else {
            for (index, block) in pageResolvedBlocks.enumerated() {
                var lines: [String] = []
                lines.append("[\(index + 1)] \(resolvedKind(block.kind))")

                if block.sectionPath.isEmpty {
                    lines.append("Path: [Root]")
                } else {
                    lines.append("Path: \(block.sectionPath.joined(separator: " > "))")
                }

                lines.append("Source Type: \(blockType(block.content))")

                if let bounds = block.bounds {
                    lines.append("Bounds: \(boundsDescription(bounds))")
                }

                lines.append(
                    """
                    Text:
                    \(block.text)
                    """
                )

                output.append(lines.joined(separator: "\n"))
            }
        }

        output.append(
            """
            ========================================
            Chunks Containing Page
            ========================================
            """
        )

        let pageChunks = chunks.filter {
            $0.sourcePageNumbers.contains(page.number)
        }

        if pageChunks.isEmpty {
            output.append("[No chunks]")
        } else {
            for (index, chunk) in pageChunks.enumerated() {
                var lines: [String] = []
                lines.append("[\(index + 1)] \(chunkKind(chunk.kind))")
                lines.append("ID: \(chunk.id)")

                if let parentID = chunk.parentID {
                    lines.append("Parent: \(parentID)")
                }

                let pagesText = chunk.sourcePageNumbers
                    .map(String.init)
                    .joined(separator: ", ")
                lines.append("Pages: \(pagesText)")

                if let tableID = chunk.tableID {
                    lines.append("Table: \(tableID)")
                }

                if let rowIndex = chunk.tableRowIndex {
                    lines.append("Table Row: \(rowIndex + 1)")
                }

                if chunk.sectionPath.isEmpty {
                    lines.append("Path: [Root]")
                } else {
                    lines.append("Path: \(chunk.sectionPath.joined(separator: " > "))")
                }

                lines.append(
                    """
                    Text:
                    \(chunk.text)
                    """
                )

                output.append(lines.joined(separator: "\n"))
            }
        }

        return output.joined(separator: "\n\n")
    }

    // MARK: - Helpers

    private func paneHeader(
        title: String,
        trailing: String
    ) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(.primary)

            Spacer()

            Text(trailing)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }

    private func stageHeader(
        title: String,
        detail: String
    ) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.primary)

            Spacer()

            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func blockType(
        _ content: DocumentBlockContent
    ) -> String {
        switch content {
        case .title:
            return "Title"

        case .paragraph:
            return "Paragraph"

        case .listItem(let marker, _):
            if let marker {
                return "List item (\(marker))"
            }

            return "List item"

        case .table:
            return "Table"

        case .text:
            return "Text"
        }
    }

    private func resolvedKind(
        _ kind: ResolvedBlockKind
    ) -> String {
        switch kind {
        case .heading(let level):
            return "Heading level \(level)"

        case .paragraph:
            return "Paragraph"

        case .listItem:
            return "List item"

        case .table:
            return "Table"

        case .text:
            return "Text"
        }
    }

    private func chunkKind(
        _ kind: DocumentChunkKind
    ) -> String {
        switch kind {
        case .parent:
            return "Parent"

        case .child:
            return "Child"
        }
    }

    private func hierarchyIndent(
        for block: ResolvedBlock
    ) -> CGFloat {
        CGFloat(
            max(
                block.sectionPath.count - 1,
                0
            )
        ) * 12
    }

    private func boundsDescription(
        _ bounds: DocumentBounds
    ) -> String {
        String(
            format: "%.3f, %.3f → %.3f, %.3f",
            bounds.minX,
            bounds.minY,
            bounds.maxX,
            bounds.maxY
        )
    }

    private func stepPage(by delta: Int) {
        guard
            let document,
            let currentPageIndex
        else {
            return
        }

        let targetIndex = currentPageIndex + delta
        guard document.pages.indices.contains(targetIndex) else {
            return
        }

        selectedPageNumber = document.pages[targetIndex].number
    }

    // MARK: - Import

    private func handleImport(
        _ result: Result<[URL], Error>
    ) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else {
                return
            }

            Task {
                await parse(url)
            }

        case .failure(let error):
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func parse(
        _ url: URL
    ) async {
        isParsing = true
        errorMessage = nil

        document = nil
        resolvedDocument = nil
        chunks = []

        renderedImage = nil
        selectedPageNumber = nil

        let hasAccess =
            url.startAccessingSecurityScopedResource()

        defer {
            if hasAccess {
                url.stopAccessingSecurityScopedResource()
            }

            isParsing = false
        }

        do {
            let parser = PDFDocumentParser(
                renderScale: parseRenderScale
            )

            let parsed = try await parser.parse(
                url: url
            )

            let resolver = StructureHierarchyResolver()
            let resolved = resolver.resolve(parsed)

            let chunker = StructureAwareChunker(
                maxWords: maxWords
            )

            let documentChunks = chunker.chunk(parsed)

            pdfURL = url
            document = parsed
            resolvedDocument = resolved
            chunks = documentChunks

            selectedPageNumber = parsed.pages.first?.number

            updateRenderedPage()

        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Render Inspection

    @MainActor
    private func updateRenderedPage() {
        guard
            let pdfURL,
            let pageNumber = selectedPageNumber
        else {
            renderedImage = nil
            return
        }

        let hasAccess =
            pdfURL.startAccessingSecurityScopedResource()

        defer {
            if hasAccess {
                pdfURL.stopAccessingSecurityScopedResource()
            }
        }

        guard
            let pdf = PDFDocument(url: pdfURL),
            let page = pdf.page(at: pageNumber - 1)
        else {
            renderedImage = nil
            return
        }

        renderedImage = renderPreviewImage(for: page, scale: previewRenderScale)
    }

    private func renderPreviewImage(
        for page: PDFPage,
        scale: CGFloat
    ) -> CGImage? {
        let cropBox = page.bounds(for: .cropBox)
        guard cropBox.width > 0, cropBox.height > 0 else {
            return nil
        }

        let pixelWidth = max(Int((cropBox.width * scale).rounded(.up)), 1)
        let pixelHeight = max(Int((cropBox.height * scale).rounded(.up)), 1)

        guard let context = CGContext(
            data: nil,
            width: pixelWidth,
            height: pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -cropBox.origin.x, y: -cropBox.origin.y)
        page.draw(with: .cropBox, to: context)

        return context.makeImage()
    }
}

#endif
