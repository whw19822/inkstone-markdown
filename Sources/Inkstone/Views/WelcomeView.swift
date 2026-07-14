import SwiftUI

struct WelcomeView: View {
    @EnvironmentObject private var workspace: WorkspaceModel

    private var currentWorkspaceName: String? {
        workspace.rootURL?.lastPathComponent
    }

    private var otherRecentWorkspaces: [URL] {
        workspace.recentWorkspaces.filter { recentURL in
            recentURL.standardizedFileURL != workspace.rootURL?.standardizedFileURL
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                brand
                introduction
                actions

                if !otherRecentWorkspaces.isEmpty {
                    recentWorkspaces
                }
            }
            .frame(maxWidth: 760, alignment: .leading)
            .padding(.horizontal, 44)
            .padding(.top, 64)
            .padding(.bottom, 56)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var brand: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 11)
                    .fill(Color.accentColor.gradient)
                Image(systemName: "text.book.closed.fill")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(.white)
            }
            .frame(width: 42, height: 42)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text("Inkstone")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                Text("Native · Offline · Plain text")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Inkstone. Native, offline, plain text.")
    }

    private var introduction: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(currentWorkspaceName.map { "\($0) is ready." } ?? "Your Markdown, on your Mac.")
                .font(.system(size: 32, weight: .bold, design: .rounded))
                .tracking(-0.8)
                .accessibilityAddTraits(.isHeader)

            if let currentWorkspaceName {
                Text("Choose a file in the sidebar, or create a Markdown file in \(currentWorkspaceName). Your work stays in this local folder.")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .lineSpacing(2)
                    .frame(maxWidth: 560, alignment: .leading)
            } else {
                Text("Open a local folder to find, edit, and read Markdown. Your files stay local and remain standard plain text.")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .lineSpacing(2)
                    .frame(maxWidth: 560, alignment: .leading)
            }
        }
        .padding(.top, 32)
    }

    @ViewBuilder
    private var actions: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 190, maximum: 240), spacing: 12)], spacing: 12) {
            if currentWorkspaceName != nil {
                WelcomeAction(
                    title: "New Markdown File",
                    subtitle: "Create it in this workspace",
                    symbol: "doc.badge.plus",
                    isPrimary: true
                ) {
                    workspace.createFileInWorkspace()
                }
                WelcomeAction(title: "Open Document", subtitle: "Open a Markdown file from elsewhere", symbol: "doc.text") {
                    workspace.chooseDocument()
                }
                WelcomeAction(title: "Switch Workspace", subtitle: "Open a different local folder", symbol: "folder") {
                    workspace.chooseWorkspace()
                }
            } else {
                WelcomeAction(
                    title: "Open Workspace",
                    subtitle: "Browse a local folder of Markdown files",
                    symbol: "folder",
                    isPrimary: true
                ) {
                    workspace.chooseWorkspace()
                }
                WelcomeAction(title: "Open Document", subtitle: "Open an existing Markdown file", symbol: "doc.text") {
                    workspace.chooseDocument()
                }
                WelcomeAction(title: "New Untitled Document", subtitle: "Start outside a workspace", symbol: "square.and.pencil") {
                    workspace.newDocument()
                }
            }
        }
        .padding(.top, 32)
    }

    private var recentWorkspaces: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(currentWorkspaceName == nil ? "Recent workspaces" : "Other workspaces")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.bottom, 3)
                .accessibilityAddTraits(.isHeader)

            ForEach(otherRecentWorkspaces.prefix(4), id: \.path) { url in
                RecentWorkspaceButton(url: url) {
                    workspace.openWorkspace(url)
                }
            }
        }
        .frame(maxWidth: 520)
        .padding(.top, 32)
    }
}

private struct WelcomeAction: View {
    let title: String
    let subtitle: String
    let symbol: String
    var isPrimary = false
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isFocused: Bool
    @State private var isHovering = false

    private var isEmphasized: Bool {
        isPrimary || isHovering || isFocused
    }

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
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(15)
            .frame(minHeight: 112)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isPrimary ? Color.accentColor.opacity(0.1) : Color(nsColor: .controlBackgroundColor))
                    .shadow(color: .black.opacity(isHovering ? 0.09 : 0.035), radius: isHovering ? 12 : 5, y: 3)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(
                        isEmphasized ? Color.accentColor.opacity(isFocused ? 0.85 : (isHovering ? 0.5 : 0.32)) : Color.primary.opacity(0.12),
                        lineWidth: isFocused ? 2 : 1
                    )
            )
            .scaleEffect(isHovering && !reduceMotion ? 1.015 : 1)
        }
        .buttonStyle(.plain)
        .focused($isFocused)
        .accessibilityLabel(title)
        .accessibilityHint(subtitle)
        .onHover { hovering in
            if reduceMotion {
                isHovering = hovering
            } else {
                withAnimation(.easeOut(duration: 0.14)) { isHovering = hovering }
            }
        }
    }
}

private struct RecentWorkspaceButton: View {
    let url: URL
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isFocused: Bool
    @State private var isHovering = false

    private var parentPath: String {
        url.deletingLastPathComponent().path(percentEncoded: false)
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: "folder")
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(url.lastPathComponent)
                        .foregroundStyle(.primary)
                    Text(parentPath)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: 44)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(
                        isFocused ? Color.accentColor : Color.primary.opacity(isHovering ? 0.18 : 0.1),
                        lineWidth: isFocused ? 2 : 1
                    )
            )
        }
        .buttonStyle(.plain)
        .focused($isFocused)
        .accessibilityLabel("\(url.lastPathComponent), \(parentPath)")
        .accessibilityHint("Open this local Markdown workspace")
        .onHover { hovering in
            if reduceMotion {
                isHovering = hovering
            } else {
                withAnimation(.easeOut(duration: 0.12)) { isHovering = hovering }
            }
        }
    }
}
