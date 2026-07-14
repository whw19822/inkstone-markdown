import AppKit
import SwiftUI

struct SidebarView: View {
    @EnvironmentObject private var workspace: WorkspaceModel

    private var hasSearchQuery: Bool {
        !workspace.workspaceSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            workspaceHeader
            Divider()

            if workspace.rootURL != nil {
                searchField
                Divider()
            }

            workspaceContent

            Divider()
            sidebarFooter
        }
        .background(.ultraThinMaterial)
        .sheet(isPresented: $workspace.isQuickOpenPresented) {
            QuickOpenView()
                .environmentObject(workspace)
        }
    }

    @ViewBuilder
    private var workspaceContent: some View {
        if workspace.rootURL == nil {
            emptyWorkspace
        } else if hasSearchQuery {
            WorkspaceSearchResultsView()
        } else if workspace.isLoadingWorkspaceTree && workspace.fileTree.isEmpty {
            VStack(spacing: 10) {
                Spacer()
                ProgressView()
                    .controlSize(.small)
                Text("Loading workspace…")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Loading workspace files")
        } else if workspace.fileTree.isEmpty {
            emptyFolder
        } else {
            List {
                Section("FILES") {
                    ForEach(workspace.fileTree) { node in
                        FileTreeNodeView(node: node)
                    }
                }
            }
            .listStyle(.sidebar)
            .accessibilityLabel("Workspace files")
        }
    }

    private var searchField: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("Search files and content", text: $workspace.workspaceSearchQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .accessibilityLabel("Search workspace files and content")
            if !workspace.workspaceSearchQuery.isEmpty {
                Button {
                    workspace.workspaceSearchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Clear Search")
                .accessibilityLabel("Clear workspace search")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 36)
    }

    private var sidebarFooter: some View {
        HStack(spacing: 4) {
            Button {
                workspace.createFileInWorkspace()
            } label: {
                Image(systemName: "doc.badge.plus")
                    .frame(width: 32, height: 32)
            }
            .disabled(workspace.rootURL == nil)
            .help("New File")
            .accessibilityLabel("New Markdown file in workspace")

            Button {
                workspace.chooseWorkspace()
            } label: {
                Image(systemName: "folder.badge.plus")
                    .frame(width: 32, height: 32)
            }
            .help("Open Workspace")
            .accessibilityLabel("Open workspace")

            Spacer()

            if workspace.isIndexingWorkspace {
                ProgressView()
                    .controlSize(.mini)
                    .help("Indexing workspace for search")
                    .accessibilityLabel("Indexing workspace for search")
            } else if workspace.rootURL != nil {
                Text("\(workspace.indexedDocumentCount)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .help("\(workspace.indexedDocumentCount) searchable documents")
                    .accessibilityLabel("\(workspace.indexedDocumentCount) searchable documents")
            }

            Button {
                workspace.refreshFileTree()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .frame(width: 32, height: 32)
            }
            .disabled(workspace.rootURL == nil)
            .help("Refresh Workspace")
            .accessibilityLabel("Refresh workspace files and search index")
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        .frame(height: 36)
    }

    private var workspaceHeader: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 7)
                    .fill(Color.accentColor.gradient)
                Image(systemName: "text.book.closed.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 28, height: 28)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1) {
                Text("INKSTONE")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.1)
                    .foregroundStyle(.secondary)
                Text(workspace.rootURL?.lastPathComponent ?? "No Workspace")
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
            }
            Spacer()
            Menu {
                Button("Quick Open…") { workspace.presentQuickOpen() }
                    .disabled(workspace.rootURL == nil)
                Divider()
                Button("Open Workspace…") { workspace.chooseWorkspace() }
                Button("Open Document…") { workspace.chooseDocument() }
                if let rootURL = workspace.rootURL {
                    Divider()
                    Button("Reveal in Finder") { workspace.revealInFinder(rootURL) }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 32, height: 32)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: 30, height: 30)
            .contentShape(Rectangle())
            .help("Workspace Actions")
            .accessibilityLabel("Workspace actions")
        }
        .padding(.horizontal, 12)
        .frame(height: 52)
        .accessibilityElement(children: .contain)
    }

    private var emptyWorkspace: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "folder")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            Text("Open a folder to browse\nyour Markdown library.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Open Workspace") { workspace.chooseWorkspace() }
                .controlSize(.small)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private var emptyFolder: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "doc.text")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            Text("This workspace has no\nMarkdown files yet.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Create File") { workspace.createFileInWorkspace() }
                .controlSize(.small)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

private struct FileTreeNodeView: View {
    @EnvironmentObject private var workspace: WorkspaceModel
    let node: FileNode

    private var isExpanded: Bool {
        workspace.isDirectoryExpanded(node.url)
    }

    var body: some View {
        if node.isDirectory {
            DisclosureGroup(isExpanded: Binding(
                get: { workspace.isDirectoryExpanded(node.url) },
                set: { workspace.setDirectoryExpanded(node.url, isExpanded: $0) }
            )) {
                if workspace.isLoadingDirectory(node.url) {
                    HStack(spacing: 7) {
                        ProgressView()
                            .controlSize(.mini)
                        Text("Loading…")
                            .foregroundStyle(.secondary)
                    }
                    .font(.system(size: 11.5))
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Loading \(node.name) folder")
                }
                ForEach(workspace.children(of: node.url)) { child in
                    FileTreeNodeView(node: child)
                }
            } label: {
                Label(node.name, systemImage: isExpanded ? "folder.fill" : "folder")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .contextMenu { contextMenu }
            }
            .onAppear {
                if isExpanded { workspace.loadDirectory(node.url) }
            }
            .accessibilityLabel("\(node.name), folder")
            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
            .accessibilityHint("Expand to load this folder")
        } else {
            Button {
                workspace.openDocument(node.url)
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: isSelected ? "doc.text.fill" : "doc.text")
                        .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                        .accessibilityHidden(true)
                    Text(node.name)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .font(.system(size: 12.5))
            .contextMenu { contextMenu }
            .accessibilityLabel(node.name)
            .accessibilityValue(isSelected ? "Open and selected" : "File")
            .accessibilityHint("Open Markdown document")
        }
    }

    private var isSelected: Bool {
        workspace.selectedDocument?.url?.standardizedFileURL == node.url.standardizedFileURL
    }

    @ViewBuilder
    private var contextMenu: some View {
        if node.isDirectory {
            Button("New Markdown File") { workspace.createFileInWorkspace(in: node.url) }
        } else {
            Button("Open") { workspace.openDocument(node.url) }
        }
        Button("Reveal in Finder") { workspace.revealInFinder(node.url) }
        Button("Rename…") { workspace.rename(node) }
        Divider()
        Button("Move to Trash", role: .destructive) { workspace.moveToTrash(node) }
    }
}

private struct WorkspaceSearchResultsView: View {
    @EnvironmentObject private var workspace: WorkspaceModel

    var body: some View {
        if workspace.workspaceSearchResults.isEmpty {
            VStack(spacing: 10) {
                Spacer()
                if workspace.isIndexingWorkspace {
                    ProgressView()
                        .controlSize(.small)
                    Text("Indexing workspace…")
                } else {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.system(size: 26, weight: .light))
                        .accessibilityHidden(true)
                    Text("No matching documents")
                }
                Spacer()
            }
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
        } else {
            List(workspace.workspaceSearchResults) { result in
                WorkspaceSearchResultRow(result: result) {
                    workspace.openSearchResult(result)
                }
            }
            .listStyle(.sidebar)
            .accessibilityLabel("Workspace search results")
        }
    }
}

private struct WorkspaceSearchResultRow: View {
    let result: WorkspaceSearchResult
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "doc.text")
                    .foregroundStyle(.secondary)
                    .padding(.top, 2)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(result.name)
                        .font(.system(size: 12.5, weight: .medium))
                        .lineLimit(1)
                    Text(result.relativePath)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if let preview = result.contentPreview {
                        Text(preview)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.tertiary)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Open \(result.name)")
        .accessibilityValue(result.relativePath)
        .accessibilityHint(result.contentPreview ?? "Markdown document")
    }
}

private struct QuickOpenView: View {
    @EnvironmentObject private var workspace: WorkspaceModel
    @FocusState private var searchIsFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Type a filename or words in a document", text: $workspace.workspaceSearchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 16))
                    .focused($searchIsFocused)
                    .onSubmit(openFirstResult)
                    .accessibilityLabel("Quick Open filename or content search")
                if workspace.isIndexingWorkspace {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel("Indexing workspace")
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 52)
            Divider()

            WorkspaceSearchResultsView()

            Divider()
            HStack {
                Text(workspace.isIndexingWorkspace
                     ? "Building search index…"
                     : "\(workspace.indexedDocumentCount) searchable documents")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("↩ Open")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                Button("Cancel") { workspace.isQuickOpenPresented = false }
                    .keyboardShortcut(.cancelAction)
                    .controlSize(.small)
            }
            .padding(.horizontal, 14)
            .frame(height: 40)
        }
        .frame(width: 620, height: 430)
        .onAppear { searchIsFocused = true }
        .accessibilityLabel("Quick Open")
    }

    private func openFirstResult() {
        guard let result = workspace.workspaceSearchResults.first else { return }
        workspace.openSearchResult(result)
    }
}
