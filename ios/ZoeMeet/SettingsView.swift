import SwiftUI
import CaptionCore

@MainActor struct SettingsView: View {
    @ObservedObject var model: MeetingModel
    @Environment(\.dismiss) private var dismiss
    @State private var value: MobileSettings
    @State private var newKey = ""
    @State private var message = ""
    @State private var preview = ""
    @State private var testing = false
    @State private var savedKey = KeyStore.hasKey
    init(model: MeetingModel) { self.model = model; _value = State(initialValue: model.settings) }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(CaptionLanguage.allCases) { language in
                        Toggle(language.title, isOn: Binding(
                            get: { value.languages.contains(language) },
                            set: { enabled in
                                if enabled { value.languages.append(language) }
                                else if value.languages.count > 1 { value.languages.removeAll { $0 == language } }
                                value.normalize()
                            }
                        )).disabled(value.languages.count == 1 && value.languages.contains(language))
                    }
                } header: { Text("字幕顯示語言") } footer: { Text("至少選一種，可同時選五種。新選語言的翻譯從下一句開始；舊句可點重試補翻。") }
                Section("現場說的語言") {
                    Picker("辨識語言", selection: $value.spokenLanguage) {
                        Text("自動辨識／多語對話").tag("")
                        ForEach(CaptionLanguage.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    Text("知道講者使用的語言時，指定語言可提供辨識提示。字幕語言另外勾選。")
                        .font(.caption).foregroundColor(.secondary)
                }
                Section("字幕大小") {
                    Stepper("\(Int(value.fontSize)) pt", value: $value.fontSize, in: 16...36, step: 2)
                }
                Section {
                    Text(savedKey ? "OpenAI key 已儲存" : "尚未設定 OpenAI key")
                        .foregroundColor(savedKey ? .mint : .orange)
                    SecureField("貼上 OpenAI API key（留空不變更）", text: $newKey)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().textContentType(.password)
                    Text("金鑰只存在這支 iPhone 的鑰匙圈，不會同步 Mac 的 key。語音與文字直接送往 OpenAI；不經過 Zoe Meet 伺服器。")
                        .font(.caption).foregroundColor(.secondary)
                } header: { Text("OpenAI API key") }
                Section {
                    Button(testing ? "測試中…" : "儲存並測試字幕翻譯") { Task { await test() } }.disabled(testing)
                    Text("只將固定例句「Could you share the project timeline?」送往 OpenAI，不收音、不附上現場字幕，會使用 API 額度。")
                        .font(.caption).foregroundColor(.secondary)
                    if !preview.isEmpty { Text(preview).textSelection(.enabled) }
                    if !message.isEmpty { Text(message).foregroundColor(.orange) }
                }
                Section("關於") {
                    Text("Zoe Meet · iPhone 現場字幕測試版")
                    Text("Based on OwnVoice Meet by Zaious, ChronicleCore Studio. Apache License 2.0.").font(.caption)
                }
            }
            .navigationTitle("設定").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("關閉") { dismiss() }.disabled(testing) }
                ToolbarItem(placement: .confirmationAction) { Button("儲存") { if save() { dismiss() } }.disabled(testing) }
            }
            .interactiveDismissDisabled(testing)
        }
    }
    private func save() -> Bool {
        do {
            try model.saveSettings(value, newKey: newKey)
            newKey = ""; savedKey = KeyStore.hasKey; message = ""
            return true
        } catch { message = error.localizedDescription; return false }
    }
    private func test() async {
        guard save() else { return }
        testing = true; defer { testing = false }
        preview = ""
        do {
            let key = try KeyStore.read()
            let results = try await TranslationClient().translate(text: "Could you share the project timeline?", selected: value.languages, spoken: "en", context: [], key: key)
            preview = value.languages.compactMap { language in results[language.rawValue].map { "\(language.title)：\($0)" } }.joined(separator: "\n\n")
        } catch { message = "測試未完成：\(error.localizedDescription)" }
    }
}
