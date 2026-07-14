import AppKit
import SwiftUI

@main
struct InkstoneApp: App {
    @StateObject private var preferences: EditorPreferences
    @StateObject private var workspace: WorkspaceModel

    init() {
        let preferences = EditorPreferences()
        _preferences = StateObject(wrappedValue: preferences)
        _workspace = StateObject(wrappedValue: WorkspaceModel(
            preferences: preferences,
            documentSafety: nil,
            restoresState: true
        ))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(workspace)
                .environmentObject(preferences)
                .frame(minWidth: 920, minHeight: 620)
                .onOpenURL { url in
                    workspace.openFromExternalEvent(url)
                }
        }
        .defaultSize(width: 1280, height: 820)
        .windowStyle(.hiddenTitleBar)
        .commands {
            InkstoneCommands(workspace: workspace, preferences: preferences)
        }

        Settings {
            SettingsView()
                .environmentObject(preferences)
                .frame(width: 520, height: 380)
        }
    }
}

struct InkstoneCommands: Commands {
    @ObservedObject var workspace: WorkspaceModel
    @ObservedObject var preferences: EditorPreferences

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Document") { workspace.newDocument() }
                .keyboardShortcut("n")
            Button("New File in Workspace") { workspace.createFileInWorkspace() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(workspace.rootURL == nil)
            Divider()
            Button("Open…") { workspace.chooseDocument() }
                .keyboardShortcut("o")
            Button("Open Workspace…") { workspace.chooseWorkspace() }
                .keyboardShortcut("o", modifiers: [.command, .shift])
            Button("Quick Open…") { workspace.presentQuickOpen() }
                .keyboardShortcut("p")
                .disabled(workspace.rootURL == nil)
            Divider()
            Button("Close Tab") { workspace.closeSelectedDocument() }
                .keyboardShortcut("w")
        }

        CommandGroup(replacing: .saveItem) {
            Button("Save") { workspace.saveSelected() }
                .keyboardShortcut("s")
                .disabled(workspace.selectedDocument == nil)
            Button("Save As…") { workspace.saveSelectedAs() }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(workspace.selectedDocument == nil)
            Button("Export HTML…") { workspace.exportSelectedHTML() }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(workspace.selectedDocument == nil)
            Button("Export PDF…") { workspace.exportSelectedPDF() }
                .disabled(workspace.selectedDocument == nil)
        }

        CommandMenu("Format") {
            formatButton("Bold", command: .bold, key: "b")
            formatButton("Italic", command: .italic, key: "i")
            formatButton("Inline Code", command: .inlineCode, key: "`")
            formatButton("Strikethrough", command: .strikethrough)
            Divider()
            formatButton("Heading 1", command: .heading1, key: "1", modifiers: [.command, .option])
            formatButton("Heading 2", command: .heading2, key: "2", modifiers: [.command, .option])
            formatButton("Heading 3", command: .heading3, key: "3", modifiers: [.command, .option])
            formatButton("Block Quote", command: .quote, key: ">", modifiers: [.command])
            formatButton("Bulleted List", command: .bulletList, key: "8", modifiers: [.command, .shift])
            formatButton("Numbered List", command: .numberedList, key: "7", modifiers: [.command, .shift])
            formatButton("Task List", command: .taskList)
            Divider()
            formatButton("Insert Link", command: .link, key: "k")
            formatButton("Insert Image", command: .image)
            formatButton("Code Block", command: .codeBlock)
            formatButton("Horizontal Rule", command: .horizontalRule)
        }

        CommandMenu("Tabs") {
            ForEach(Array(workspace.openDocuments.indices.prefix(9)), id: \.self) { index in
                Button("Tab \(index + 1) — \(workspace.openDocuments[index].displayName)") {
                    workspace.selectDocument(at: index)
                }
                .keyboardShortcut(
                    KeyEquivalent(Character(String(index + 1))),
                    modifiers: [.command]
                )
            }
        }

        CommandGroup(after: .toolbar) {
            Divider()
            Button("Editor") { workspace.layout = .editor }
                .keyboardShortcut("1", modifiers: [.command, .control])
            Button("Split View") { workspace.layout = .split }
                .keyboardShortcut("2", modifiers: [.command, .control])
            Button("Reader") { workspace.layout = .preview }
                .keyboardShortcut("3", modifiers: [.command, .control])
            Divider()
            Toggle("Synchronized Scrolling", isOn: $preferences.synchronizedScrolling)
            Toggle("Outline", isOn: $workspace.showsOutline)
                .keyboardShortcut("l", modifiers: [.command, .option])
            Button("Toggle Sidebar") { workspace.toggleSidebar() }
                .keyboardShortcut("s", modifiers: [.command, .control])
        }
    }

    @ViewBuilder
    private func formatButton(
        _ title: String,
        command: MarkdownFormatCommand,
        key: KeyEquivalent? = nil,
        modifiers: EventModifiers = [.command]
    ) -> some View {
        if let key {
            Button(title) { NotificationCenter.default.post(name: .markdownFormat, object: command) }
                .keyboardShortcut(key, modifiers: modifiers)
        } else {
            Button(title) { NotificationCenter.default.post(name: .markdownFormat, object: command) }
        }
    }
}
