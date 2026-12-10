import SwiftUI
import CaptionCore

@MainActor struct MeetingView: View {
    @ObservedObject var model: MeetingModel
    @State private var showSettings = false
    @State private var confirmClear = false
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack {
                    Text(model.isDemo ? "DEMO 示範" : "現場字幕").font(.caption.bold()).foregroundColor(model.isDemo ? .orange : .mint)
                    Spacer()
                    Toggle("跟隨最新", isOn: $model.followLatest).font(.caption).fixedSize()
                }.padding(.horizontal).padding(.vertical, 8)
                ScrollViewReader { reader in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 20) {
                            if model.captions.isEmpty {
                                VStack(alignment: .leading, spacing: 14) {
                                    Image(systemName: "waveform").font(.largeTitle).foregroundColor(.mint)
                                    Text("聽現場，看懂每一句").font(.title2.bold())
                                    Text("預設顯示日文、英文與繁體中文。\n到「設定」可改選德文、韓文或其他組合。")
                                        .foregroundColor(.secondary)
                                    Button("先看五種語言的 Demo") { model.demo() }.buttonStyle(.bordered)
                                        .disabled(model.phase != .idle)
                                }.padding(.vertical, 40)
                            }
                            ForEach(model.captions) { caption in
                                CaptionCard(caption: caption, languages: model.settings.languages, fontSize: model.settings.fontSize) {
                                    model.enqueue(caption.id)
                                }.id(caption.id)
                            }
                            Color.clear.frame(height: 1).id("latest")
                        }.padding()
                    }
                    .onChange(of: model.captions) { _ in
                        if model.followLatest { reader.scrollTo("latest", anchor: .bottom) }
                    }
                }
                VStack(spacing: 10) {
                    Text(model.status).font(.callout).foregroundColor(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityLabel("收音狀態：\(model.status)")
                    if model.phase == .listening { ProgressView(value: model.level).tint(.mint).accessibilityLabel("麥克風音量") }
                    HStack {
                        Button {
                            if model.phase == .idle { model.start() } else { model.stop() }
                        } label: {
                            Label(buttonTitle, systemImage: model.phase == .idle ? "mic.fill" : "stop.fill")
                                .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 8)
                        }.buttonStyle(.borderedProminent).tint(model.phase == .idle ? .teal : .red)
                            .disabled(model.phase == .finishing)
                        if !model.captions.isEmpty {
                            ShareLink(item: model.transcript) { Image(systemName: "square.and.arrow.up").font(.title2).padding(8) }
                                .accessibilityLabel("分享字幕文字")
                        }
                    }
                    Text("聲音會送往 OpenAI 辨識與翻譯，API 另計費。不保存音檔；離開 App 會停止收音。畫面保留最近 300 句，可分享匯出。")
                        .font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                }.padding().background(.ultraThinMaterial)
            }
            .navigationTitle("Zoe Meet").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("清除") { confirmClear = true }.disabled(model.phase != .idle || model.captions.isEmpty)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showSettings = true } label: { Label("設定", systemImage: "gearshape") }
                        .disabled(model.phase != .idle)
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView(model: model) }
            .confirmationDialog("清除畫面上的字幕？若要保留，請先分享匯出。", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("清除字幕", role: .destructive) { model.clear() }
            }
        }
    }
    private var buttonTitle: String {
        switch model.phase {
        case .idle: return "開始聆聽"
        case .preparing: return "取消準備"
        case .listening: return "停止聆聽"
        case .finishing: return "正在完成最後一句…"
        }
    }
}

private struct CaptionCard: View {
    let caption: Caption
    let languages: [CaptionLanguage]
    let fontSize: Double
    let retry: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !languages.contains(where: { caption.text(for: $0, spoken: caption.sourceLanguage) != nil }) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("原文\(caption.isFinal ? "" : " · 辨識中")").font(.caption).foregroundColor(.secondary)
                    Text(caption.source.isEmpty ? "正在辨識…" : caption.source).foregroundColor(.secondary)
                }
            }
            ForEach(languages) { language in
                VStack(alignment: .leading, spacing: 4) {
                    Text(language.title).font(.caption.bold()).foregroundColor(color(language))
                    Text(caption.text(for: language, spoken: caption.sourceLanguage) ?? (caption.isFinal ? "等待翻譯…" : "等待這一句說完…"))
                        .foregroundColor(caption.text(for: language, spoken: caption.sourceLanguage) == nil ? .secondary : .primary)
                }
            }
            if let error = caption.error { Text(error).font(.callout).foregroundColor(.orange) }
            if caption.isFinal && (caption.error != nil || languages.contains(where: { caption.text(for: $0, spoken: caption.sourceLanguage) == nil })) {
                Button("重試這一句翻譯", action: retry).font(.callout).buttonStyle(.bordered)
            }
        }
        .font(.system(size: fontSize)).textSelection(.enabled)
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 16))
    }
    private func color(_ language: CaptionLanguage) -> Color {
        switch language { case .ja: return .cyan; case .en: return .mint; case .zh: return .yellow; case .de: return .orange; case .ko: return .purple }
    }
}
