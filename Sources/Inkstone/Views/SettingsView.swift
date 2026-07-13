import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var preferences: EditorPreferences

    var body: some View {
        TabView {
            Form {
                Picker("Appearance", selection: $preferences.theme) {
                    ForEach(AppTheme.allCases) { theme in
                        Text(theme.title).tag(theme)
                    }
                }
                .pickerStyle(.segmented)

                Toggle("Check spelling while typing", isOn: $preferences.spellCheck)
                Toggle("Synchronize editor and reader scrolling", isOn: $preferences.synchronizedScrolling)
            }
            .formStyle(.grouped)
            .padding(8)
            .tabItem { Label("General", systemImage: "gearshape") }

            Form {
                Picker("Typeface", selection: $preferences.typeface) {
                    ForEach(EditorTypeface.allCases) { typeface in
                        Text(typeface.title).tag(typeface)
                    }
                }
                HStack {
                    Slider(value: $preferences.editorFontSize, in: 12...24, step: 1)
                    Text("\(Int(preferences.editorFontSize)) pt")
                        .monospacedDigit()
                        .frame(width: 42, alignment: .trailing)
                }
                LabeledContent("Line spacing") {
                    Picker("Line spacing", selection: $preferences.lineHeight) {
                        Text("Compact").tag(1.3)
                        Text("Comfortable").tag(1.55)
                        Text("Relaxed").tag(1.8)
                    }
                    .labelsHidden()
                    .frame(width: 150)
                }
                Toggle("Show line numbers", isOn: $preferences.showLineNumbers)
            }
            .formStyle(.grouped)
            .padding(8)
            .tabItem { Label("Editor", systemImage: "textformat") }
        }
        .padding(.top, 8)
    }
}
