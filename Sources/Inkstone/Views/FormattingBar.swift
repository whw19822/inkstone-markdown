import SwiftUI

struct FormattingBar: View {
    @EnvironmentObject private var workspace: WorkspaceModel
    @ObservedObject var document: MarkdownDocument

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

            if document.isDirty {
                Circle()
                    .fill(Color.secondary)
                    .frame(width: 6, height: 6)
                    .frame(width: 18, height: 24)
                    .help("Edited")
            } else {
                Image(systemName: "checkmark.circle")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(width: 18, height: 24)
                    .help("Saved")
            }
            Button {
                workspace.saveSelected()
            } label: {
                Image(systemName: "square.and.arrow.down")
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help("Save (⌘S)")
        }
        .padding(.trailing, 7)
        .frame(height: 34)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.72))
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
            .font(.system(size: 11.5, weight: .medium))
            .frame(width: 25, height: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .help(title)
    }
}
