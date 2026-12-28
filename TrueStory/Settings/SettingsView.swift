import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var glyphs: GlyphStore

    @AppStorage(SettingsKeys.serverURL) private var serverURL = SettingsKeys.defaultServerURL
    @AppStorage(SettingsKeys.model) private var model = SettingsKeys.defaultModel
    @AppStorage(SettingsKeys.apiKey) private var apiKey = ""
    @AppStorage(SettingsKeys.pencilOnly) private var pencilOnly = true
    @AppStorage(SettingsKeys.voiceLanguage) private var voiceLanguage: AppLanguage = .auto

    @State private var testResult: String?
    @State private var isTesting = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        CalibrationView()
                    } label: {
                        LabeledContent("Your handwriting",
                                       value: "\(glyphs.library.completedCount) of \(GlyphLibrary.allCharacters.count) letters")
                    }
                } header: {
                    Text("Rewrite in my handwriting")
                } footer: {
                    Text("Write each letter a few times so TrueStory can rewrite corrected words in your own handwriting.")
                }

                Section {
                    TextField("Server address", text: $serverURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    TextField("Model", text: $model)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("API key (only for cloud services)", text: $apiKey)
                    Button {
                        Task { await test() }
                    } label: {
                        HStack {
                            Text("Test connection")
                            if isTesting { Spacer(); ProgressView() }
                        }
                    }
                    if let testResult {
                        Text(testResult).font(.app(.callout)).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("AI correction")
                } footer: {
                    Text("Your Mac mini running Ollama, reached over Tailscale. Example: http://mac-mini:11434 or http://100.x.y.z:11434. Leave the API key empty for Ollama.")
                }

                Section("Writing") {
                    Toggle("Draw only with Apple Pencil", isOn: $pencilOnly)
                    Text("When on, your finger scrolls the page instead of drawing.")
                        .font(.app(.footnote))
                        .foregroundStyle(.secondary)
                }

                Section {
                    NavigationLink {
                        RemindersSettingsView()
                    } label: {
                        Label("Study reminders", systemImage: "bell.badge")
                    }
                } footer: {
                    Text("Reminders to review your latest notes, and after each lecture.")
                }

                Section("Voice memos") {
                    Picker("Language", selection: $voiceLanguage) {
                        ForEach(AppLanguage.allCases) { Text($0.label).tag($0) }
                    }
                }

                Section("About") {
                    LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–")
                    Text("Notes, recordings and handwriting samples are stored only on this iPad (Files › On My iPad › TrueStory).")
                        .font(.app(.footnote))
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .appStyle()
    }

    private func test() async {
        isTesting = true
        defer { isTesting = false }
        do {
            let service = try CorrectionServiceFactory.current()
            testResult = try await service.testConnection()
        } catch {
            testResult = error.localizedDescription
        }
    }
}
