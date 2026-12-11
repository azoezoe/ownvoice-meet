# Zoe Meet：iPhone 現場字幕

原生 SwiftUI 個人測試版，最低 iOS 16。用手機麥克風聽現場演講或對話；日文、英文、繁體中文、德文、韓文可任意勾選，預設日／英／中。會議說話語言另選，預設自動辨識。

目前是開發中的 iOS 原始碼，不是已簽署、可直接安裝的 IPA；Mac 0.3.0 App 未更動。

## 功能

- 原生單一畫面、大字字幕、音量表、跟隨最新／停留閱讀、文字分享匯出。
- OpenAI `gpt-live-transcribe` 即時辨識；24 kHz PCM16 單聲道。語音在停頓時或最長約 6 秒分段提交，避免連續演講遲遲沒有翻譯。
- 使用 `gpt-6-luna` 一次翻譯所有選定目標語言；已知原文語言可直接顯示，中文一律要求台灣繁體。顯示原文等待翻譯，錯誤與重試按鈕另列。
- 最多兩筆翻譯同時進行，排隊與記憶體有上限；最近 300 句保留在畫面，重新啟動不保存。
- 五語離線 Demo；固定例句翻譯測試不收音、不附帶現場字幕。
- 用戶自行輸入自己的 OpenAI key，存在此 iPhone 專用 Keychain 項目；不從 Mac 複製金鑰、不存入偏好檔、不送往 Zoe Meet 伺服器。
- 第一版只在前景收音。切到背景／鎖定、通話中斷、音訊裝置切換或網路傳送積壓時停止，回來後手動重新開始。麥克風權限提示造成的暫時 inactive 不會取消準備。
- 按停止會先停止麥克風，再提交尚未完成的最後一段；等待網路有時間上限。

音訊及字幕會送往 OpenAI，API 使用另計費；不會在手機儲存音檔。這不是離線翻譯，也不擷取其他 App 的系統聲音。

## 安裝到自己的 iPhone

1. 在 Mac 安裝完整 **Xcode**，首次開啟並完成所需元件安裝。只有 Command Line Tools 不足以建置 iOS App。
2. 開啟 `ios/ZoeMeet.xcodeproj`，選 `ZoeMeet` scheme。
3. 在 target 的 Signing & Capabilities 選自己的 Team，使用 Automatic Signing；若自己的帳號要求不同 bundle ID，可修改 `io.github.azoezoe.zoe-meet.ios`。
4. 連接 iPhone，在 Xcode 選取裝置；依手機提示完成信任與 Developer Mode，按 Run。
5. 先按 Demo，測試德／英／中與韓／英／中。開「設定」輸入自己的 OpenAI key、儲存，再做固定例句翻譯測試。
6. 確認翻譯測試通過後，按「開始聆聽」，允許麥克風，用短句測試實際現場收音。無需在這個聊天貼上金鑰。

實體裝置需要使用自己的簽章。CI 的未簽章 build 不能直接當成可安裝 IPA；尚未進行 TestFlight 或 App Store 發布。

## 測試與建置

```sh
swift test --package-path ios/CaptionCore
xcodebuild -project ios/ZoeMeet.xcodeproj -scheme ZoeMeet \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

`CaptionCore` 不依賴 SwiftUI、AVFoundation 或第三方套件，測試涵蓋五語選擇、原文顯示、語音分段、停止時提交、PCM 分框、Realtime 協定、亂序完成，以及模擬 HTTP 的翻譯成功／缺欄位／拒絕金鑰。測試不收音、不使用真實金鑰、不呼叫付費 API。

Xcode 專案由 `python3 ios/generate-project.py` 產生；新增 Swift 檔案後重新執行。GitHub Actions `iOS onsite captions` 會執行測試，並建置模擬器與未簽章實體裝置版本。實機收音、權限、鎖定／背景、長時間演講、耗電與真實 API 仍需另行驗證，建置成功不等於這些測試通過。

## 來源與授權

Based on OwnVoice Meet by Zaious, ChronicleCore Studio. 保留上游 Apache 2.0 LICENSE 與 NOTICE，App 名稱使用 Zoe Meet。iOS 介面與串接以 Swift 實作，沿用既有字幕設計與翻譯規則；語音分段概念與 Mac 版一致。LICENSE 與 NOTICE 也會放進 App bundle。

- [OpenAI Realtime transcription](https://developers.openai.com/api/docs/guides/realtime-transcription)
- [OpenAI GPT-6 Luna](https://developers.openai.com/api/docs/models/gpt-6-luna)
- [Apple microphone permission](https://developer.apple.com/documentation/avfaudio/avaudioapplication)

## 本次驗證環境

2026-12-11：已在本機安裝 Xcode 27.2、Swift 6.4.2 與 iOS 27.2 SDK／Simulator runtime。本機 12 個核心測試、模擬器版及未簽章 iPhone arm64 版編譯通過，先前只有 Command Line Tools 的限制已解除。

指定 iPhone 模擬器的 Debug 架構設定亦已修正並重建通過；Device Hub 畫面操作連線中斷，字幕 Demo、手機實際收音與雲端翻譯仍未實機驗證。具體證據與後續簽章安裝步驟見 [驗證記錄](../docs/IOS_VALIDATION.md)。
