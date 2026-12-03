import Foundation
import Combine
import Carbon

enum OnlineEngineKind: String, CaseIterable, Identifiable {
    case zhipu = "zhipu"
    case openai = "openai"
    case offlineOnly = "offlineOnly"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .zhipu: return "智谱 BigModel"
        case .openai: return "通用 OpenAI API"
        case .offlineOnly: return "仅 Apple 离线"
        }
    }
}

enum SourceLanguageMode: String, CaseIterable, Identifiable {
    case englishOnly = "en"
    case japaneseOnly = "ja"
    case chineseOnly = "zh-Hans"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .englishOnly: return "仅识别英语（默认）"
        case .japaneseOnly: return "仅识别日语"
        case .chineseOnly: return "仅识别简体中文"
        }
    }

    var localeIdentifier: String { rawValue }

    var promptName: String {
        switch self {
        case .englishOnly: return "English"
        case .japaneseOnly: return "Japanese"
        case .chineseOnly: return "Simplified Chinese"
        }
    }
}

enum TargetLanguageOption: String, CaseIterable, Identifiable {
    case zhHans = "zh-Hans"
    case en = "en"
    case ja = "ja"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .zhHans: return "简体中文（默认）"
        case .en: return "英语"
        case .ja: return "日语"
        }
    }

    var localeIdentifier: String { rawValue }

    var promptName: String {
        switch self {
        case .zhHans: return "Simplified Chinese"
        case .en: return "English"
        case .ja: return "Japanese"
        }
    }
}

enum MuteShortcutOption: String, CaseIterable, Identifiable {
    case optionM = "optionM"
    case controlOptionM = "controlOptionM"
    case commandShiftM = "commandShiftM"
    case optionT = "optionT"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .optionM: return "⌥ M（默认）"
        case .controlOptionM: return "⌃ ⌥ M"
        case .commandShiftM: return "⌘ ⇧ M"
        case .optionT: return "⌥ T"
        }
    }

    var shortLabel: String {
        switch self {
        case .optionM: return "⌥M"
        case .controlOptionM: return "⌃⌥M"
        case .commandShiftM: return "⌘⇧M"
        case .optionT: return "⌥T"
        }
    }

    var keyCode: UInt32 {
        switch self {
        case .optionM, .controlOptionM, .commandShiftM: return UInt32(kVK_ANSI_M)
        case .optionT: return UInt32(kVK_ANSI_T)
        }
    }

    var carbonModifiers: UInt32 {
        switch self {
        case .optionM, .optionT: return UInt32(optionKey)
        case .controlOptionM: return UInt32(controlKey | optionKey)
        case .commandShiftM: return UInt32(cmdKey | shiftKey)
        }
    }
}

enum EngineBadge: Equatable {
    case zhipu(String)
    case openai(String)
    case appleOffline
    case appleFallback(String)
    case csGlossaryOffline

    var label: String {
        switch self {
        case .zhipu(let model): return "智谱 · \(model)"
        case .openai(let model): return "OpenAI · \(model)"
        case .appleOffline: return "Apple 离线"
        case .appleFallback(let reason): return "Apple 离线（\(reason)）"
        case .csGlossaryOffline: return "CS 术语库 · 离线"
        }
    }

    var isOnline: Bool {
        switch self {
        case .zhipu, .openai: return true
        case .appleOffline, .appleFallback, .csGlossaryOffline: return false
        }
    }
}

struct PreparedSelection {
    let text: String
    let wasTruncated: Bool
    let originalCharCount: Int
}

@MainActor
final class HUDViewModel: ObservableObject {
    @Published var sourceText: String = ""
    @Published var translatedText: String = ""
    @Published var isLoading: Bool = false
    @Published var isStreaming: Bool = false
    @Published var wasTruncated: Bool = false
    @Published var badge: EngineBadge = .appleOffline
    @Published var elapsedSeconds: Double? = nil
    @Published var errorMessage: String? = nil
    @Published var copiedFeedback: Bool = false
    @Published var showSourcePreview: Bool = true
}

@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    private let defaults = UserDefaults.standard

    @Published var isMuted: Bool {
        didSet { defaults.set(isMuted, forKey: "isMuted") }
    }

    @Published var engineKind: OnlineEngineKind {
        didSet { defaults.set(engineKind.rawValue, forKey: "engineKind") }
    }

    // Zhipu BigModel config
    @Published var zhipuBaseURL: String {
        didSet { defaults.set(zhipuBaseURL, forKey: "zhipuBaseURL") }
    }
    @Published var zhipuModel: String {
        didSet { defaults.set(zhipuModel, forKey: "zhipuModel") }
    }
    @Published var zhipuDisableThinking: Bool {
        didSet { defaults.set(zhipuDisableThinking, forKey: "zhipuDisableThinking") }
    }
    @Published var zhipuApiKey: String {
        didSet { SecretsStore.shared.zhipuApiKey = zhipuApiKey }
    }

    // Generic OpenAI-compatible config
    @Published var openaiBaseURL: String {
        didSet { defaults.set(openaiBaseURL, forKey: "openaiBaseURL") }
    }
    @Published var openaiModel: String {
        didSet { defaults.set(openaiModel, forKey: "openaiModel") }
    }
    @Published var openaiApiKey: String {
        didSet { SecretsStore.shared.openaiApiKey = openaiApiKey }
    }

    // Fallback & timeout
    @Published var autoFallbackToOffline: Bool {
        didSet { defaults.set(autoFallbackToOffline, forKey: "autoFallbackToOffline") }
    }
    @Published var onlineTimeoutSeconds: Double {
        didSet { defaults.set(onlineTimeoutSeconds, forKey: "onlineTimeoutSeconds") }
    }

    // Language (hidden in background settings, never shown in HUD)
    @Published var sourceLanguage: SourceLanguageMode {
        didSet { defaults.set(sourceLanguage.rawValue, forKey: "sourceLanguage") }
    }
    @Published var targetLanguage: TargetLanguageOption {
        didSet { defaults.set(targetLanguage.rawValue, forKey: "targetLanguage") }
    }
    @Published var preferCSDomain: Bool {
        didSet { defaults.set(preferCSDomain, forKey: "preferCSDomain") }
    }

    // Display & behavior
    @Published var showSourcePreview: Bool {
        didSet { defaults.set(showSourcePreview, forKey: "showSourcePreview") }
    }
    @Published var muteShortcut: MuteShortcutOption {
        didSet { defaults.set(muteShortcut.rawValue, forKey: "muteShortcut") }
    }
    @Published var excludedBundleIDs: [String] {
        didSet { defaults.set(excludedBundleIDs, forKey: "excludedBundleIDs") }
    }

    // Max input length before truncation (no scrollbar design)
    static let maxInputCharacters: Int = 1200

    private init() {
        self.isMuted = defaults.bool(forKey: "isMuted")
        self.engineKind = OnlineEngineKind(rawValue: defaults.string(forKey: "engineKind") ?? "") ?? .zhipu
        self.zhipuBaseURL = defaults.string(forKey: "zhipuBaseURL") ?? "https://open.bigmodel.cn/api/paas/v4/chat/completions"
        self.zhipuModel = defaults.string(forKey: "zhipuModel") ?? "glm-4-flash"
        if defaults.object(forKey: "zhipuDisableThinking") == nil {
            self.zhipuDisableThinking = true
        } else {
            self.zhipuDisableThinking = defaults.bool(forKey: "zhipuDisableThinking")
        }
        self.zhipuApiKey = SecretsStore.shared.zhipuApiKey

        self.openaiBaseURL = defaults.string(forKey: "openaiBaseURL") ?? "https://api.openai.com/v1/chat/completions"
        self.openaiModel = defaults.string(forKey: "openaiModel") ?? "gpt-4o-mini"
        self.openaiApiKey = SecretsStore.shared.openaiApiKey

        if defaults.object(forKey: "autoFallbackToOffline") == nil {
            self.autoFallbackToOffline = true
        } else {
            self.autoFallbackToOffline = defaults.bool(forKey: "autoFallbackToOffline")
        }
        let savedTimeout = defaults.double(forKey: "onlineTimeoutSeconds")
        self.onlineTimeoutSeconds = savedTimeout > 0 ? savedTimeout : 3.5

        self.sourceLanguage = SourceLanguageMode(rawValue: defaults.string(forKey: "sourceLanguage") ?? "") ?? .englishOnly
        self.targetLanguage = TargetLanguageOption(rawValue: defaults.string(forKey: "targetLanguage") ?? "") ?? .zhHans
        if defaults.object(forKey: "preferCSDomain") == nil {
            self.preferCSDomain = true
        } else {
            self.preferCSDomain = defaults.bool(forKey: "preferCSDomain")
        }

        if defaults.object(forKey: "showSourcePreview") == nil {
            self.showSourcePreview = true
        } else {
            self.showSourcePreview = defaults.bool(forKey: "showSourcePreview")
        }
        self.muteShortcut = MuteShortcutOption(rawValue: defaults.string(forKey: "muteShortcut") ?? "") ?? .optionM
        self.excludedBundleIDs = defaults.stringArray(forKey: "excludedBundleIDs") ?? []
    }

    var activeOnlineCredentialsConfigured: Bool {
        switch engineKind {
        case .zhipu:
            return !zhipuApiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .openai:
            return !openaiApiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .offlineOnly:
            return false
        }
    }

    var statusSummary: String {
        switch engineKind {
        case .offlineOnly:
            return "Apple 离线"
        case .zhipu:
            return activeOnlineCredentialsConfigured
                ? "智谱 \(zhipuModel)（离线自动回退）"
                : "智谱未填 Key → 当前走 Apple 离线"
        case .openai:
            return activeOnlineCredentialsConfigured
                ? "OpenAI \(openaiModel)（离线自动回退）"
                : "OpenAI 未填 Key → 当前走 Apple 离线"
        }
    }
}
