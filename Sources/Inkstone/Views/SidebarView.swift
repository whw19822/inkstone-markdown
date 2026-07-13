import AppKit
import SwiftUI

struct SidebarView: View {
    @EnvironmentObject private var workspace: WorkspaceModel

    var body: some View {
        VStack(spacing: 0) {
            workspaceHeader
            Divider()

            if workspace.rootURL == nil {
                emptyWorkspace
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
            }

            Divider()
            HStack(spacing: 4) {
                Button {
                    workspace.createFileInWorkspace()
                } label: {
                    Image(systemName: "doc.badge.plus")
                }
                .disabled(workspace.rootURL == nil)
                .help("New File")
                Button {
                    workspace.chooseWorkspace()
                } label: {
                    Image(systemName: "folder.badge.plus")
                }
                .help("Open Workspace")
                Spacer()
                Button {
                    workspace.refreshFileTree()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(workspace.rootURL == nil)
                .help("Refresh")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .frame(height: 34)
        }
        .background(.ultraThinMaterial)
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
                    .frame(width: 20, height: 20)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: 28, height: 28)
            .contentShape(Rectangle())
            .help("Workspace Actions")
            .accessibilityLabel("Workspace Actions")
        }
        .padding(.horizontal, 12)
        .frame(height: 52)
    }

    private var emptyWorkspace: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "folder")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(.tertiary)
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
    @State private var isExpanded = true

    var body: some View {
        if node.isDirectory {
            DisclosureGroup(isExpanded: $isExpanded) {
                ForEach(node.children ?? []) { child in
                    FileTreeNodeView(node: child)
                }
            } label: {
                Label(node.name, systemImage: isExpanded ? "folder.fill" : "folder")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .contextMenu { contextMenu }
            }
        } else {
            Button {
                workspace.openDocument(node.url)
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: workspace.selectedDocument?.url == node.url ? "doc.text.fill" : "doc.text")
                        .foregroundStyle(workspace.selectedDocument?.url == node.url ? Color.accentColor : Color.secondary)
                    Text(node.name)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .font(.system(size: 12.5))
            .contextMenu { contextMenu }
        }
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
