import AppKit
import SwiftUI

struct RootView: View {
    @EnvironmentObject private var workspace: WorkspaceModel
    @EnvironmentObject private var preferences: EditorPreferences

    var body: some View {
        NavigationSplitView(columnVisibility: $workspace.columnVisibility) {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 210, ideal: 248, max: 340)
        } detail: {
            Group {
                if let document = workspace.selectedDocument {
                    DocumentWorkspaceView(document: document)
                } else {
                    WelcomeView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .textBackgroundColor))
        }
        .preferredColorScheme(preferences.theme.colorScheme)
        .toolbar {
            ToolbarItemGroup(placement: .principal) {
                ForEach(EditorLayout.allCases) { layout in
                    Toggle(isOn: layoutBinding(for: layout)) {
                        Label(layout.title, systemImage: layout.symbol)
                    }
                    .toggleStyle(.button)
                    .labelStyle(.iconOnly)
                    .help(layout.title)
                    .disabled(workspace.selectedDocument == nil)
                }
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    workspace.showsOutline.toggle()
                } label: {
                    Label("Outline", systemImage: "list.bullet.indent")
                }
                .help("Toggle Outline (⌥⌘L)")
                .disabled(workspace.selectedDocument == nil)

                Menu {
                    Picker("Appearance", selection: $preferences.theme) {
                        ForEach(AppTheme.allCases) { theme in
                            Text(theme.title).tag(theme)
                        }
                    }
                    Divider()
                    Button("Refresh Workspace") { workspace.refreshFileTree() }
                } label: {
                    Label("Appearance", systemImage: appearanceSymbol)
                }
            }
        }
        .alert("Inkstone", isPresented: Binding(
            get: { workspace.errorMessage != nil },
            set: { if !$0 { workspace.errorMessage = nil } }
        )) {
            Button("OK") { workspace.errorMessage = nil }
        } message: {
            Text(workspace.errorMessage ?? "An unknown error occurred.")
        }
    }

    private var appearanceSymbol: String {
        switch preferences.theme {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max"
        case .dark: "moon"
        }
    }

    private func layoutBinding(for layout: EditorLayout) -> Binding<Bool> {
        Binding(
            get: { workspace.layout == layout },
            set: { isSelected in
                if isSelected { workspace.layout = layout }
            }
        )
    }
}

struct DocumentWorkspaceView: View {
    @EnvironmentObject private var workspace: WorkspaceModel
    @EnvironmentObject private var preferences: EditorPreferences
    @ObservedObject var document: MarkdownDocument

    private var headings: [MarkdownHeading] { MarkdownRenderer.outline(document.text) }

    var body: some View {
        VStack(spacing: 0) {
            DocumentTabsView()
            Divider()
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    FormattingBar(document: document)
                    Divider()
                    editorContent
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    Divider()
                    StatusBar(document: document)
                }
                .frame(minWidth: 410)
                .layoutPriority(1)

                if workspace.showsOutline {
                    Divider()
                    OutlinePanel(headings: headings)
                        .frame(minWidth: 176, idealWidth: 214, maxWidth: 260)
                }
            }
        }
    }

    @ViewBuilder
    private var editorContent: some View {
        switch workspace.layout {
        case .editor:
            editor
        case .preview:
            preview
        case .split:
            HSplitView {
                editor
                    .frame(minWidth: 205, idealWidth: 420, maxWidth: .infinity)
                preview
                    .frame(minWidth: 205, idealWidth: 420, maxWidth: .infinity)
            }
        }
    }

    private var editor: some View {
        MarkdownTextView(
            documentID: document.id,
            text: Binding(
                get: { document.text },
                set: { document.text = $0 }
            ),
            fontSize: preferences.editorFontSize,
            typeface: preferences.typeface,
            lineHeight: preferences.lineHeight,
            spellCheck: preferences.spellCheck,
            showLineNumbers: preferences.showLineNumbers,
            synchronizedScrolling: preferences.synchronizedScrolling && workspace.layout == .split,
            baseURL: document.directoryURL,
            onMetricsChange: { metrics in
                if document.cursor != metrics { document.cursor = metrics }
            }
        )
        .background(Color(nsColor: .textBackgroundColor))
    }

    private var preview: some View {
        MarkdownPreview(
            documentID: document.id,
            markdown: document.text,
            baseURL: document.directoryURL,
            theme: preferences.theme,
            synchronizedScrolling: preferences.synchronizedScrolling && workspace.layout == .split
        )
        .background(Color(nsColor: .textBackgroundColor))
    }
}

struct DocumentTabsView: View {
    @EnvironmentObject private var workspace: WorkspaceModel

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ForEach(workspace.openDocuments) { document in
                    DocumentTab(
                        document: document,
                        isSelected: document.id == workspace.selectedDocumentID,
                        select: { workspace.select(document) },
                        close: { workspace.close(document) }
                    )
                }
                Button {
                    workspace.newDocument()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .medium))
                        .frame(width: 30, height: 32)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("New Document")
                Color.clear.frame(width: 8)
            }
        }
        .frame(height: 34)
        .background(.bar)
    }
}

private struct DocumentTab: View {
    @ObservedObject var document: MarkdownDocument
    let isSelected: Bool
    let select: () -> Void
    let close: () -> Void
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "doc.text")
                .font(.system(size: 11))
                .foregroundStyle(isSelected ? Color.accentColor : .secondary)
            Text(document.displayName)
                .font(.system(size: 12.5, weight: isSelected ? .medium : .regular))
                .lineLimit(1)
            if document.isDirty && !isHovering {
                Circle()
                    .fill(Color.secondary)
                    .frame(width: 6, height: 6)
            } else {
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .semibold))
                        .frame(width: 14, height: 14)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 11)
        .frame(height: 33)
        .background(isSelected ? Color(nsColor: .textBackgroundColor) : Color.clear)
        .overlay(alignment: .bottom) {
            if isSelected { Rectangle().fill(Color.accentColor).frame(height: 1.5) }
        }
        .overlay(alignment: .trailing) { Divider() }
        .contentShape(Rectangle())
        .onTapGesture(perform: select)
        .onHover { isHovering = $0 }
        .contextMenu {
            Button("Close", action: close)
            if let url = document.url {
                Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            }
        }
    }
}

struct StatusBar: View {
    @ObservedObject var document: MarkdownDocument

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) {
                locationLabel(fullPath: true)
                Spacer(minLength: 12)
                selectionLabel
                Text("\(document.cursor.words) words")
                Text("\(document.cursor.characters) characters")
                cursorLabel
            }

            HStack(spacing: 12) {
                locationLabel(fullPath: false)
                Spacer(minLength: 8)
                Text("\(document.cursor.words) words")
                cursorLabel
            }

            HStack(spacing: 10) {
                Text("\(document.cursor.words)w")
                Spacer(minLength: 4)
                cursorLabel
            }
        }
        .font(.system(size: 10.5))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .frame(height: 25)
        .background(.bar)
    }

    @ViewBuilder
    private var selectionLabel: some View {
        if document.cursor.selectionLength > 0 {
            Text("\(document.cursor.selectionLength) selected")
        }
    }

    private var cursorLabel: some View {
        Text("Ln \(document.cursor.line), Col \(document.cursor.column)")
            .fixedSize()
    }

    private func locationLabel(fullPath: Bool) -> some View {
        Label(
            fullPath ? (document.url?.path(percentEncoded: false) ?? "Unsaved document") : document.displayName,
            systemImage: document.url == nil ? "icloud.slash" : "folder"
        )
        .lineLimit(1)
        .truncationMode(.middle)
    }
}
