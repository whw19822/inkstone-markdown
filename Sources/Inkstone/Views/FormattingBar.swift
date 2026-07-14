import Accessibility
import SwiftUI

struct FormattingBar: View {
    @EnvironmentObject private var workspace: WorkspaceModel
    @ObservedObject var document: MarkdownDocument
    @FocusState private var isSaveFocused: Bool

    var body: some View {
        HStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 3) {
                    FormatButton(title: "Heading 1", symbol: "textformat.size.larger", command: .heading1)
                    FormatButton(title: "Heading 2", text: "H₂", command: .heading2)
                    barDivider
                    FormatButton(title: "Bold", symbol: "bold", command: .bold)
                    FormatButton(title: "Italic", symbol: "italic", command: .italic)
                    FormatButton(title: "Strikethrough", symbol: "strikethrough", command: .strikethrough)
                    FormatButton(title: "Inline Code", symbol: "chevron.left.forwardslash.chevron.right", command: .inlineCode)
                    barDivider
                    FormatButton(title: "Bulleted List", symbol: "list.bullet", command: .bulletList)
                    FormatButton(title: "Numbered List", symbol: "list.number", command: .numberedList)
                    FormatButton(title: "Task List", symbol: "checklist", command: .taskList)
                    FormatButton(title: "Block Quote", symbol: "text.quote", command: .quote)
                    barDivider
                    FormatButton(title: "Link", symbol: "link", command: .link)
                    FormatButton(title: "Image", symbol: "photo", command: .image)
                    FormatButton(title: "Code Block", symbol: "curlybraces", command: .codeBlock)
                }
                .padding(.leading, 7)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Divider().frame(height: 17)

            ZStack {
                if document.isDirty {
                    Circle()
                        .fill(Color.secondary)
                        .frame(width: 7, height: 7)
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: "checkmark.circle")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
            .frame(width: 30, height: 30)
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Document status")
            .accessibilityValue(document.isDirty ? "Unsaved changes" : "Saved")
            .help(document.isDirty ? "Unsaved changes" : "Saved")

            Button {
                workspace.saveSelected()
            } label: {
                Image(systemName: "square.and.arrow.down")
                    .frame(width: 30, height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(isSaveFocused ? Color.primary.opacity(0.08) : .clear)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(isSaveFocused ? Color.accentColor : .clear, lineWidth: 1.5)
                    )
            }
            .buttonStyle(.plain)
            .focused($isSaveFocused)
            .accessibilityLabel("Save document")
            .accessibilityHint(document.url == nil ? "Choose a location and save this document" : "Save changes to disk")
            .help("Save (⌘S)")
        }
        .padding(.trailing, 7)
        .frame(height: 38)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.72))
        .onChange(of: document.isDirty) { _, isDirty in
            AccessibilityNotification.Announcement(
                isDirty ? "Unsaved changes in \(document.displayName)" : "\(document.displayName) saved"
            ).post()
        }
    }

    private var barDivider: some View {
        Divider().frame(height: 16).padding(.horizontal, 4)
    }
}

private struct FormatButton: View {
    let title: String
    var symbol: String?
    var text: String?
    let command: MarkdownFormatCommand
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isFocused: Bool
    @State private var isHovering = false

    init(title: String, symbol: String, command: MarkdownFormatCommand) {
        self.title = title
        self.symbol = symbol
        self.command = command
    }

    init(title: String, text: String, command: MarkdownFormatCommand) {
        self.title = title
        self.text = text
        self.command = command
    }

    var body: some View {
        Button {
            NotificationCenter.default.post(name: .markdownFormat, object: command)
        } label: {
            Group {
                if let symbol { Image(systemName: symbol) }
                else { Text(text ?? "") }
            }
            .font(.system(size: 12.5, weight: .medium))
            .frame(width: 30, height: 30)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(isHovering || isFocused ? Color.primary.opacity(0.08) : .clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(isFocused ? Color.accentColor : .clear, lineWidth: 1.5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .focused($isFocused)
        .accessibilityLabel(title)
        .accessibilityHint("Apply \(title.lowercased()) formatting")
        .help(title)
        .onHover { hovering in
            if reduceMotion {
                isHovering = hovering
            } else {
                withAnimation(.easeOut(duration: 0.12)) { isHovering = hovering }
            }
        }
    }
}
