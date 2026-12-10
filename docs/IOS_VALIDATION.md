# iOS 現場字幕原型驗證（2026-12-11）

原始碼分支：`codex/ios-onsite`。App 版本：0.1.0（尚未發布）。Mac 0.3.0 App 不受影響。

## 已確認

- 五種字幕顯示語言：日文、英文、繁體中文、德文、韓文，任選一至五種，預設日／英／中。辨識語言另選，預設自動。
- 本機 Swift 5.8.1、macOS 13.3 SDK 對全部 CaptionCore 檔案型別檢查通過。
- iOS Swift 檔案語法檢查、Info.plist／PrivacyInfo.xcprivacy／Xcode project 格式檢查通過；專案產生器結果可重現，所有 App Swift 檔案均包含在 target 中。
- [GitHub Actions 核心測試工作](https://github.com/azoezoe/ownvoice-meet/actions/runs/48591813271/job/149313652892)：Swift 6.0 Linux 容器，12 個 XCTest 通過，0 失敗。
- 核心測試包含五語選擇、來源語言與翻譯分離、偏好儲存、300 ms 預收音、停頓／連續演講分段、停止時提交最後片段、PCM 分框、亂序字幕完成、Realtime session 格式，以及模擬 HTTP 的翻譯成功／缺少語言／401。
- 既有 Mac 前端建置與 35 個測試仍通過。
- 測試只用合成 PCM、固定文字與模擬 HTTP；沒有收音、讀取使用者金鑰或呼叫付費 API。

## 未完成與阻礙

- [完整 iOS 編譯工作](https://github.com/azoezoe/ownvoice-meet/actions/runs/48591813271/job/149313652890) 在此記錄時仍等待 GitHub 分配 `macos-15-intel` runner，尚無 Xcode 編譯結果。先前 ARM Mac runner 同樣沒有開始執行。不能將排隊或核心測試通過視為 iOS 編譯成功。
- 本機只有 Command Line Tools，Spotlight 亦未找到完整 Xcode；缺少 iOS SDK。SPM 在本機因 SDK PlatformPath 缺少而無法啟動測試，已改由遠端 Linux 執行核心測試。
- 尚未產出已簽署的 IPA、安裝到使用者 iPhone、進行 TestFlight／App Store 發布。
- 手機實際收音、麥克風授權、真實五語翻譯、停止／鎖定／背景／來電／藍牙裝置切換，以及長時間演講的準確率與耗電皆未實機驗證。

## 下一步

安裝並開啟完整 Xcode，完成其元件安裝。在 `ios/ZoeMeet.xcodeproj` 選擇自己的簽章 Team，連接 iPhone 執行；先測 Demo 與固定例句，再授權麥克風測短句。手機端需自行輸入自己的 OpenAI API key，存入 iPhone Keychain；沒有複製 Mac 上的金鑰。

操作與開發步驟見 [iOS README](../ios/README.md)。
