import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var preferences: EditorPreferences

    var body: some View {
        TabView {
            generalSettings
                .tabItem { Label("General", systemImage: "gearshape") }

            editorSettings
                .tabItem { Label("Editor", systemImage: "textformat") }

            readerSettings
                .tabItem { Label("Reader", systemImage: "book.pages") }
        }
        .padding(.top, 8)
        .accessibilityLabel("Inkstone settings")
    }

    private var generalSettings: some View {
        Form {
            Section("When Inkstone Opens") {
                Picker("Launch behavior", selection: $preferences.launchBehavior) {
                    ForEach(AppLaunchBehavior.allCases) { behavior in
                        Text(behavior.title).tag(behavior)
                    }
                }
                .accessibilityValue(preferences.launchBehavior.title)
                .accessibilityHint("Choose what Inkstone restores when it opens")

                Text(preferences.launchBehavior.description)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section("Appearance") {
                Picker("Theme", selection: $preferences.theme) {
                    ForEach(AppTheme.allCases) { theme in
                        Text(theme.title).tag(theme)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityValue(preferences.theme.title)
                .accessibilityHint("Choose the app color appearance")
            }
        }
        .settingsFormStyle()
    }

    private var editorSettings: some View {
        Form {
            Section("Document Defaults") {
                Picker("Open documents in", selection: $preferences.defaultDocumentLayout) {
                    ForEach(EditorLayout.allCases) { layout in
                        Text(layout.title).tag(layout)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityValue(preferences.defaultDocumentLayout.title)
                .accessibilityHint("Choose the initial layout for documents opened later")

                Text("This is the starting mode for newly opened documents. You can switch modes at any time.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section("Saving") {
                Toggle("Save changes automatically", isOn: $preferences.autosaveEnabled)
                    .accessibilityHint("Write changes to disk after you pause typing")

                if preferences.autosaveEnabled {
                    LabeledContent("Save after") {
                        HStack(spacing: 10) {
                            Slider(
                                value: $preferences.autosaveDelay,
                                in: EditorPreferences.autosaveDelayRange,
                                step: 0.1
                            )
                            .frame(width: 150)
                            .accessibilityLabel("Autosave delay")
                            .accessibilityValue(autosaveDelayLabel)
                            .accessibilityHint("Adjust how long Inkstone waits after typing before saving")

                            Text(autosaveDelayLabel)
                                .monospacedDigit()
                                .frame(width: 74, alignment: .trailing)
                                .accessibilityHidden(true)
                        }
                    }
                }

                Text(preferences.autosaveEnabled
                     ? "Changes are saved after you pause typing. Recovery snapshots remain available if saving is interrupted."
                     : "Changes remain recoverable, but files are written only when you choose Save.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section("Writing") {
                Picker("Typeface", selection: $preferences.typeface) {
                    ForEach(EditorTypeface.allCases) { typeface in
                        Text(typeface.title).tag(typeface)
                    }
                }
                .accessibilityValue(preferences.typeface.title)
                .accessibilityHint("Choose the editor typeface")

                LabeledContent("Text size") {
                    HStack(spacing: 10) {
                        Slider(value: $preferences.editorFontSize, in: 12...24, step: 1)
                            .frame(width: 150)
                            .accessibilityLabel("Editor text size")
                            .accessibilityValue("\(Int(preferences.editorFontSize)) points")
                            .accessibilityHint("Adjust the text size in the Markdown editor")
                        Text("\(Int(preferences.editorFontSize)) pt")
                            .monospacedDigit()
                            .frame(width: 44, alignment: .trailing)
                            .accessibilityHidden(true)
                    }
                }

                LabeledContent("Line spacing") {
                    Picker("Line spacing", selection: $preferences.lineHeight) {
                        Text("Compact").tag(1.3)
                        Text("Comfortable").tag(1.55)
                        Text("Relaxed").tag(1.8)
                    }
                    .labelsHidden()
                    .frame(width: 150)
                    .accessibilityLabel("Editor line spacing")
                    .accessibilityValue(lineSpacingLabel)
                    .accessibilityHint("Choose the spacing between editor lines")
                }

                Toggle("Check spelling while typing", isOn: $preferences.spellCheck)
                    .accessibilityHint("Underline possible spelling errors in the editor")
                Toggle("Show line numbers", isOn: $preferences.showLineNumbers)
                    .accessibilityHint("Show line numbers beside the Markdown source")
            }
        }
        .settingsFormStyle()
    }

    private var readerSettings: some View {
        Form {
            Section("Reader Navigation") {
                Toggle("Show workspace sidebar", isOn: $preferences.readerShowsSidebar)
                    .accessibilityHint("Keep workspace navigation visible in Reader")
                Toggle("Show document outline", isOn: $preferences.readerShowsOutline)
                    .accessibilityHint("Keep heading navigation visible in Reader")
                Toggle("Show document tabs", isOn: $preferences.readerShowsDocumentTabs)
                    .accessibilityHint("Keep open document tabs visible in Reader")

                Text("Reader hides editing controls by default. Turn on only the navigation you want to keep visible.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section("Split View") {
                Toggle("Synchronize editor and reader scrolling", isOn: $preferences.synchronizedScrolling)
                    .accessibilityHint("Keep the Markdown source and rendered preview at corresponding positions")
                Text("Keeps the source and rendered document aligned while you edit in Split View.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .settingsFormStyle()
    }

    private var autosaveDelayLabel: String {
        let value = preferences.autosaveDelay
        return value == 1 ? "1.0 second" : String(format: "%.1f seconds", value)
    }

    private var lineSpacingLabel: String {
        switch preferences.lineHeight {
        case 1.3: "Compact"
        case 1.8: "Relaxed"
        default: "Comfortable"
        }
    }
}

private extension View {
    func settingsFormStyle() -> some View {
        formStyle(.grouped)
            .padding(8)
    }
}
