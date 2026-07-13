import SwiftUI

struct OutlinePanel: View {
    let headings: [MarkdownHeading]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("OUTLINE")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.15)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(headings.count)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .frame(height: 34)

            Divider()

            if headings.isEmpty {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "list.bullet.indent")
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(.tertiary)
                    Text("Add headings to build\na document outline.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 12)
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
                                    Text(heading.title)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                    Spacer(minLength: 0)
                                }
                                .font(.system(size: heading.level == 1 ? 12.5 : 11.8, weight: heading.level == 1 ? .semibold : .regular))
                                .foregroundStyle(heading.level <= 2 ? .primary : .secondary)
                                .padding(.leading, CGFloat(max(0, heading.level - 1)) * 11)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 7)
                }
            }
        }
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.55))
    }
}
