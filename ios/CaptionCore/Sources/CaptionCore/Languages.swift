import Foundation

public enum CaptionLanguage: String, Codable, CaseIterable, Identifiable {
    case ja, en, zh, de, ko
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .ja: return "日文 · 日本語"
        case .en: return "英文 · English"
        case .zh: return "繁體中文"
        case .de: return "德文 · Deutsch"
        case .ko: return "韓文 · 한국어"
        }
    }
    public var instruction: String {
        switch self {
        case .ja: return "natural Japanese"
        case .en: return "natural English"
        case .zh: return "Traditional Chinese as used in Taiwan, never Simplified Chinese"
        case .de: return "natural German"
        case .ko: return "natural Korean"
        }
    }
    public static let defaults: [Self] = [.ja, .en, .zh]
    public static func normalize(_ codes: [String]) -> [Self] {
        allCases.filter { codes.contains($0.rawValue) }
    }
    public static func targets(_ selected: [Self], source: String) -> [Self] {
        selected.filter { $0 == .zh || $0.rawValue != source }
    }
}

public struct MobileSettings: Codable, Equatable {
    public var languages: [CaptionLanguage] = CaptionLanguage.defaults
    public var spokenLanguage = ""
    public var fontSize: Double = 22
    public init() {}
    public mutating func normalize() {
        languages = CaptionLanguage.normalize(languages.map(\.rawValue))
        if languages.isEmpty { languages = CaptionLanguage.defaults }
        if !([""] + CaptionLanguage.allCases.map(\.rawValue)).contains(spokenLanguage) { spokenLanguage = "" }
        if !fontSize.isFinite { fontSize = 22 }
        fontSize = min(36, max(16, fontSize))
    }
}

public struct Caption: Identifiable, Equatable {
    public let id: String
    public var source: String
    public var translations: [String: String] = [:]
    public var sourceLanguage = ""
    public var isFinal = false
    public var error: String?
    public init(id: String, source: String = "") { self.id = id; self.source = source }
    public func text(for language: CaptionLanguage, spoken: String) -> String? {
        if let translated = translations[language.rawValue], !translated.isEmpty { return translated }
        if language.rawValue == spoken && language != .zh && !source.isEmpty { return source }
        return nil
    }
}

public enum CaptionFailure: LocalizedError {
    case message(String)
    public var errorDescription: String? { if case .message(let s) = self { return s }; return nil }
}
