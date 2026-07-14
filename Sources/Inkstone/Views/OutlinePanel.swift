import SwiftUI

struct OutlinePanel: View {
    let headings: [MarkdownHeading]
    @FocusState private var focusedHeadingID: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("OUTLINE")
                    .font(.system(size: 12, weight: .bold))
                    .tracking(1)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(headings.count)")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .frame(height: 36)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Document outline")
            .accessibilityValue(outlineCountLabel)

            Divider()

            if headings.isEmpty {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "list.bullet.indent")
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text("Add headings to build\na document outline.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 12)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Document outline is empty")
                .accessibilityHint("Add Markdown headings to navigate this document")
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(headings) { heading in
                            Button {
                                NotificationCenter.default.post(
                                    name: .previewScrollToHeading,
                                    object: nil,
                                    userInfo: ["id": heading.id, "range": heading.sourceRange]
                                )
                            } label: {
                                HStack(spacing: 7) {
                                    Circle()
                                        .fill(heading.level <= 2 ? Color.accentColor : Color.secondary.opacity(0.45))
                                        .frame(width: heading.level <= 2 ? 5 : 3, height: heading.level <= 2 ? 5 : 3)
                                        .accessibilityHidden(true)
                                    Text(heading.title)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                    Spacer(minLength: 0)
                                }
                                .font(.system(size: heading.level == 1 ? 13 : 12.5, weight: heading.level == 1 ? .semibold : .regular))
                                .foregroundStyle(heading.level <= 2 ? .primary : .secondary)
                                .padding(.leading, CGFloat(max(0, heading.level - 1)) * 11)
                                .padding(.horizontal, 11)
                                .frame(minHeight: 34)
                                .background(
                                    RoundedRectangle(cornerRadius: 5)
                                        .fill(focusedHeadingID == heading.id ? Color.accentColor.opacity(0.1) : .clear)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 5)
                                        .stroke(focusedHeadingID == heading.id ? Color.accentColor : .clear, lineWidth: 1.5)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .focused($focusedHeadingID, equals: heading.id)
                            .accessibilityLabel(heading.title)
                            .accessibilityValue("Heading level \(heading.level)")
                            .accessibilityHint("Move the document to this heading")
                        }
                    }
                    .padding(.vertical, 7)
                }
            }
        }
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.55))
    }

    private var outlineCountLabel: String {
        headings.count == 1 ? "1 heading" : "\(headings.count) headings"
    }
}
