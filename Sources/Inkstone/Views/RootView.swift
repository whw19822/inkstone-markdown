import AppKit
import SwiftUI

struct RootView: View {
    @EnvironmentObject private var workspace: WorkspaceModel
    @EnvironmentObject private var preferences: EditorPreferences
    @State private var knownDocumentIDs: Set<UUID> = []
    @State private var columnVisibilityBeforeReader: NavigationSplitViewVisibility?

    private var isReading: Bool {
        workspace.selectedDocument != nil && workspace.layout == .preview
    }

    private var selectedDocumentHasHeadings: Bool {
        guard let document = workspace.selectedDocument else { return false }
        return !MarkdownRenderer.outline(document.text).isEmpty
    }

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
                if isReading {
                    Label("Reader", systemImage: EditorLayout.preview.symbol)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Reader mode")
                } else {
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
            }
            ToolbarItemGroup(placement: .primaryAction) {
                if isReading {
                    if selectedDocumentHasHeadings {
                        Toggle(isOn: $preferences.readerShowsOutline) {
                            Label("Outline", systemImage: "list.bullet.indent")
                        }
                        .toggleStyle(.button)
                        .labelStyle(.iconOnly)
                        .help(preferences.readerShowsOutline ? "Hide Reader Outline" : "Show Reader Outline")
                    }

                    Button {
                        workspace.layout = .editor
                    } label: {
                        Label("Edit", systemImage: EditorLayout.editor.symbol)
                    }
                    .labelStyle(.titleAndIcon)
                    .help("Return to Editor (⌃⌘1)")
                } else {
                    Button {
                        workspace.showsOutline.toggle()
                    } label: {
                        Label("Outline", systemImage: "list.bullet.indent")
                    }
                    .help(selectedDocumentHasHeadings ? "Toggle Outline (⌥⌘L)" : "Add a heading to use the outline")
                    .disabled(workspace.selectedDocument == nil || !selectedDocumentHasHeadings)
                }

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
        .onAppear {
            // Documents restored with the previous session keep that session's
            // layout. Only documents opened after launch use the preferred default.
            knownDocumentIDs = Set(workspace.openDocuments.map(\.id))
            if isReading {
                columnVisibilityBeforeReader = workspace.columnVisibility
                applyReaderSidebarPreference()
            }
        }
        .onChange(of: workspace.selectedDocumentID) { _, selectedDocumentID in
            guard let selectedDocumentID else {
                // Closing the final Reader tab should not strand the welcome
                // screen inside focus-mode navigation state.
                if workspace.layout == .preview {
                    workspace.layout = .editor
                }
                return
            }
            guard !knownDocumentIDs.contains(selectedDocumentID) else { return }
            knownDocumentIDs.insert(selectedDocumentID)
            workspace.layout = preferences.defaultDocumentLayout
        }
        .onChange(of: workspace.layout) { oldLayout, newLayout in
            if newLayout == .preview, oldLayout != .preview {
                columnVisibilityBeforeReader = workspace.columnVisibility
                applyReaderSidebarPreference()
            } else if oldLayout == .preview, newLayout != .preview {
                if let columnVisibilityBeforeReader {
                    workspace.columnVisibility = columnVisibilityBeforeReader
                }
                columnVisibilityBeforeReader = nil
            }
        }
        .onChange(of: preferences.readerChrome) { _, _ in
            if isReading {
                applyReaderSidebarPreference()
            }
        }
        .alert("Inkstone", isPresented: Binding(
            // A selected document conflict has richer, actionable recovery UI
            // inside the document instead of a second generic error alert.
            get: {
                workspace.errorMessage != nil
                    && workspace.selectedDocument?.hasExternalConflict != true
            },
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

    private func applyReaderSidebarPreference() {
        workspace.columnVisibility = preferences.readerChrome.showsSidebar ? .all : .detailOnly
    }
}

struct DocumentWorkspaceView: View {
    @EnvironmentObject private var workspace: WorkspaceModel
    @EnvironmentObject private var preferences: EditorPreferences
    @ObservedObject var document: MarkdownDocument

    private var headings: [MarkdownHeading] { MarkdownRenderer.outline(document.text) }

    private var isReading: Bool { workspace.layout == .preview }

    private var showsDocumentTabs: Bool {
        !isReading || preferences.readerChrome.showsDocumentTabs
    }

    private var showsOutline: Bool {
        guard !headings.isEmpty else { return false }
        return isReading ? preferences.readerChrome.showsOutline : workspace.showsOutline
    }

    var body: some View {
        VStack(spacing: 0) {
            if document.hasExternalConflict {
                ExternalConflictBanner(document: document)
                Divider()
            }
            if showsDocumentTabs {
                DocumentTabsView()
                Divider()
            }
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    if !isReading {
                        FormattingBar(document: document)
                        Divider()
                    }
                    editorContent
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if !isReading {
                        Divider()
                        StatusBar(document: document)
                    }
                }
                .frame(minWidth: 410)
                .layoutPriority(1)

                if showsOutline {
                    Divider()
                    OutlinePanel(headings: headings)
                        .frame(minWidth: 176, idealWidth: 214, maxWidth: 260)
                }
            }
        }
        .onAppear(perform: clearRedundantConflictError)
        .onChange(of: document.hasExternalConflict) { _, hasExternalConflict in
            if hasExternalConflict {
                clearRedundantConflictError()
            }
        }
    }

    private func clearRedundantConflictError() {
        if document.hasExternalConflict {
            workspace.errorMessage = nil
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

private struct ExternalConflictBanner: View {
    @EnvironmentObject private var workspace: WorkspaceModel
    @ObservedObject var document: MarkdownDocument
    @State private var showsReloadConfirmation = false
    @State private var showsReplaceConfirmation = false

    private var wasDeleted: Bool {
        document.externalChangeState == .deletedExternally
    }

    private var title: String {
        wasDeleted ? "File deleted outside Inkstone" : "File changed outside Inkstone"
    }

    private var explanation: String {
        if wasDeleted {
            return "Your text is safe in Inkstone. Autosave is paused until you save a copy or recreate the file."
        }
        return "Your Inkstone text and the file on disk are different. Autosave is paused so neither version is overwritten."
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.orange)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                Text(explanation)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            Button("Save a Copy…") {
                workspace.saveSelectedAs()
            }
            .help("Keep your Inkstone text in a different file without changing the disk version")

            Button("Reload Disk…") {
                showsReloadConfirmation = true
            }
            .disabled(wasDeleted)
            .help(wasDeleted ? "The original file no longer exists" : "Discard your Inkstone changes and use the disk version")

            Button("Replace Disk…", role: .destructive) {
                showsReplaceConfirmation = true
            }
            .help(wasDeleted ? "Recreate the deleted file from your Inkstone text" : "Overwrite the disk version with your Inkstone text")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color.orange.opacity(0.09))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("External file conflict for \(document.displayName)")
        .alert("Discard your Inkstone changes?", isPresented: $showsReloadConfirmation) {
            Button("Cancel", role: .cancel) {}
            Button("Reload from Disk", role: .destructive) {
                _ = workspace.reloadFromDisk(document)
            }
        } message: {
            Text("Reloading \(document.displayName) replaces the text in Inkstone with the version currently on disk. Your unsaved Inkstone changes will be permanently discarded.")
        }
        .alert("Replace the file on disk?", isPresented: $showsReplaceConfirmation) {
            Button("Cancel", role: .cancel) {}
            Button("Replace Disk", role: .destructive) {
                _ = workspace.overwriteExternalChanges(withLocalVersionOf: document)
            }
        } message: {
            if wasDeleted {
                Text("Replacing \(document.displayName) recreates the deleted file at its original location using the text currently in Inkstone.")
            } else {
                Text("Replacing \(document.displayName) writes the text currently in Inkstone over the externally changed file. The current disk version will be permanently lost.")
            }
        }
    }
}

struct DocumentTabsView: View {
    @EnvironmentObject private var workspace: WorkspaceModel
    @FocusState private var isNewDocumentFocused: Bool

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
                        .frame(width: 34, height: 34)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .focused($isNewDocumentFocused)
                .help("New Document")
                .accessibilityLabel("New document")
                .accessibilityHint(workspace.rootURL == nil
                    ? "Creates a recoverable untitled document"
                    : "Creates a Markdown file in the current workspace")
                .overlay {
                    if isNewDocumentFocused {
                        RoundedRectangle(cornerRadius: 5)
                            .stroke(Color.accentColor, lineWidth: 2)
                            .padding(3)
                            .allowsHitTesting(false)
                    }
                }
                Color.clear.frame(width: 8)
            }
        }
        .frame(height: 36)
        .background(.bar)
        .accessibilityLabel("Open document tabs")
    }
}

private struct DocumentTab: View {
    @ObservedObject var document: MarkdownDocument
    let isSelected: Bool
    let select: () -> Void
    let close: () -> Void
    @FocusState private var isSelectionFocused: Bool
    @FocusState private var isCloseFocused: Bool

    private var tabAccessibilityValue: String {
        [isSelected ? "Selected" : "Not selected", document.isDirty ? "Unsaved changes" : "Saved"]
            .joined(separator: ", ")
    }

    var body: some View {
        HStack(spacing: 0) {
            Button(action: select) {
                HStack(spacing: 7) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 11))
                        .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                        .accessibilityHidden(true)

                    Text(document.displayName)
                        .font(.system(size: 12.5, weight: isSelected ? .medium : .regular))
                        .lineLimit(1)

                    if document.isDirty {
                        Circle()
                            .fill(Color.secondary)
                            .frame(width: 6, height: 6)
                            .accessibilityHidden(true)
                    }
                }
                .padding(.leading, 11)
                .padding(.trailing, 7)
                .frame(minHeight: 34)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focused($isSelectionFocused)
            .accessibilityLabel(document.displayName)
            .accessibilityValue(tabAccessibilityValue)
            .accessibilityHint("Switch to this document tab")
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .overlay {
                if isSelectionFocused {
                    RoundedRectangle(cornerRadius: 5)
                        .stroke(Color.accentColor, lineWidth: 2)
                        .padding(2)
                        .allowsHitTesting(false)
                }
            }

            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .focused($isCloseFocused)
            .help(document.isDirty ? "Close and review unsaved changes" : "Close \(document.displayName)")
            .accessibilityLabel("Close \(document.displayName)")
            .accessibilityHint(document.isDirty
                ? "Closes this tab after asking whether to save its changes"
                : "Closes this document tab")
            .overlay {
                if isCloseFocused {
                    RoundedRectangle(cornerRadius: 5)
                        .stroke(Color.accentColor, lineWidth: 2)
                        .padding(2)
                        .allowsHitTesting(false)
                }
            }
        }
        .frame(height: 35)
        .background(isSelected ? Color(nsColor: .textBackgroundColor) : Color.clear)
        .overlay(alignment: .bottom) {
            if isSelected { Rectangle().fill(Color.accentColor).frame(height: 1.5) }
        }
        .overlay(alignment: .trailing) { Divider() }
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
        .font(.system(size: 11.5))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .frame(height: 30)
        .background(.bar)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Document status")
        .accessibilityValue(statusAccessibilityValue)
    }

    @ViewBuilder
    private var selectionLabel: some View {
        if document.cursor.selectionLength > 0 {
            Text("\(document.cursor.selectionLength) selected")
        }
    }

    private var cursorLabel: some View {
        Text("Line \(document.cursor.line), Column \(document.cursor.column)")
            .fixedSize()
    }

    private var statusAccessibilityValue: String {
        var parts = [
            document.displayName,
            document.isDirty ? "Unsaved changes" : "Saved",
            "\(document.cursor.words) words",
            "\(document.cursor.characters) characters"
        ]
        if document.cursor.selectionLength > 0 {
            parts.append("\(document.cursor.selectionLength) selected")
        }
        parts.append("Line \(document.cursor.line), column \(document.cursor.column)")
        return parts.joined(separator: ", ")
    }

    private func locationLabel(fullPath: Bool) -> some View {
        Label(
            fullPath ? (document.url?.path(percentEncoded: false) ?? "Unsaved document") : document.displayName,
            systemImage: document.url == nil ? "doc.badge.plus" : "folder"
        )
        .lineLimit(1)
        .truncationMode(.middle)
    }
}
