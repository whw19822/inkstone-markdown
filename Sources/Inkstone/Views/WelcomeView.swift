import SwiftUI

struct WelcomeView: View {
    @EnvironmentObject private var workspace: WorkspaceModel

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 54)
            ZStack {
                RoundedRectangle(cornerRadius: 22)
                    .fill(Color.accentColor.gradient)
                    .shadow(color: Color.accentColor.opacity(0.22), radius: 22, y: 10)
                Image(systemName: "text.book.closed.fill")
                    .font(.system(size: 38, weight: .medium))
                    .foregroundStyle(.white)
            }
            .frame(width: 82, height: 82)

            Text("Inkstone")
                .font(.system(size: 33, weight: .bold, design: .rounded))
                .tracking(-1)
                .padding(.top, 24)
            Text("A quiet place for Markdown.")
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
                .padding(.top, 5)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 178, maximum: 230), spacing: 12)], spacing: 12) {
                WelcomeAction(title: "New Document", subtitle: "Start with a blank page", symbol: "square.and.pencil") {
                    workspace.newDocument()
                }
                WelcomeAction(title: "Open Document", subtitle: "Edit an existing Markdown file", symbol: "doc.text") {
                    workspace.chooseDocument()
                }
                WelcomeAction(title: "Open Workspace", subtitle: "Browse a folder of notes", symbol: "folder") {
                    workspace.chooseWorkspace()
                }
            }
            .padding(.top, 36)
            .frame(maxWidth: 720)

            if !workspace.recentWorkspaces.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    Text("RECENT WORKSPACES")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(1.1)
                        .foregroundStyle(.secondary)
                        .padding(.bottom, 3)
                    ForEach(workspace.recentWorkspaces.prefix(4), id: \.path) { url in
                        Button {
                            workspace.openWorkspace(url)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "folder")
                                    .foregroundStyle(Color.accentColor)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(url.lastPathComponent).foregroundStyle(.primary)
                                    Text(url.deletingLastPathComponent().path(percentEncoded: false))
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.tertiary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 12)
                            .frame(height: 42)
                            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: 500)
                .padding(.top, 34)
            }
            Spacer(minLength: 54)
        }
        .padding(.horizontal, 34)
    }
}

private struct WelcomeAction: View {
    let title: String
    let subtitle: String
    let symbol: String
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 9) {
                Image(systemName: symbol)
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(15)
            .frame(height: 112)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(nsColor: .controlBackgroundColor))
                    .shadow(color: .black.opacity(isHovering ? 0.09 : 0.035), radius: isHovering ? 12 : 5, y: 3)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isHovering ? Color.accentColor.opacity(0.45) : Color.primary.opacity(0.07), lineWidth: 1)
            )
            .scaleEffect(isHovering ? 1.015 : 1)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.14)) { isHovering = hovering }
        }
    }
}
