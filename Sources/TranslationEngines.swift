import Foundation
import Network
import Translation

/// Real-time network reachability monitor using Apple Network framework.
final class NetworkMonitor: @unchecked Sendable {
    static let shared = NetworkMonitor()

    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "com.local.glancetranslate.netmonitor")
    private let lock = NSLock()
    private var _isConnected: Bool = true

    var isConnected: Bool {
        lock.lock(); defer { lock.unlock() }
        return _isConnected
    }

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            self.lock.lock()
            self._isConnected = (path.status == .satisfied)
            self.lock.unlock()
        }
        monitor.start(queue: queue)
    }
}

enum TranslationEngineError: LocalizedError {
    case missingApiKey
    case invalidURL
    case offlinePackNotInstalled(String, String)
    case httpError(Int, String)
    case timedOut
    case emptyResponse

    var errorDescription: String? {
        switch self {
        case .missingApiKey:
            return "未配置 API Key"
        case .invalidURL:
            return "API 地址格式无效"
        case .offlinePackNotInstalled(let s, let t):
            return "Apple 离线语言包（\(s) → \(t)）尚未下载，请在设置中下载"
        case .httpError(let code, let detail):
            return "接口错误 (HTTP \(code))：\(detail)"
        case .timedOut:
            return "在线请求超时"
        case .emptyResponse:
            return "未收到有效译文"
        }
    }
}

/// Local on-device translator powered by Apple's Translation framework (macOS 26+ headless TranslationSession).
actor AppleOfflineTranslator {
    private var sessions: [String: TranslationSession] = [:]

    func checkStatus(source: String, target: String) async -> LanguageAvailability.Status {
        let availability = LanguageAvailability()
        return await availability.status(
            from: Locale.Language(identifier: source),
            to: Locale.Language(identifier: target)
        )
    }

    func translate(_ text: String, source: String, target: String) async throws -> String {
        let key = "\(source)->\(target)"
        let session: TranslationSession
        if let cached = sessions[key] {
            session = cached
        } else {
            let status = await checkStatus(source: source, target: target)
            guard status == .installed else {
                throw TranslationEngineError.offlinePackNotInstalled(source, target)
            }
            let created = TranslationSession(
                installedSource: Locale.Language(identifier: source),
                target: Locale.Language(identifier: target)
            )
            sessions[key] = created
            session = created
        }

        let response = try await session.translate(text)
        return response.targetText
    }

    func clearCache() {
        sessions.removeAll()
    }
}

struct OnlineRequestConfig: Sendable {
    let kind: OnlineEngineKind
    let baseURL: String
    let apiKey: String
    let model: String
    let disableThinking: Bool
    let timeoutSeconds: Double
    let sourceName: String
    let targetName: String
    let preferCSDomain: Bool
}

struct OnlineTestResult: Sendable {
    let translatedText: String
    let ttftMs: Double
    let totalMs: Double
}

/// Shared persistent URLSession streaming translator for Zhipu BigModel and generic OpenAI-compatible APIs.
final class OpenAIStreamingTranslator: @unchecked Sendable {
    static let shared = OpenAIStreamingTranslator()

    private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.default
        config.httpMaximumConnectionsPerHost = 4
        config.waitsForConnectivity = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = URLSession(configuration: config)
    }

    func streamTranslate(
        text: String,
        config: OnlineRequestConfig,
        onPartial: @escaping @Sendable (String) -> Void
    ) async throws -> (text: String, ttftMs: Double, totalMs: Double) {
        let cleanKey = config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanKey.isEmpty else {
            throw TranslationEngineError.missingApiKey
        }

        let endpointStr = normalizeChatCompletionsURL(config.baseURL)
        guard let url = URL(string: endpointStr) else {
            throw TranslationEngineError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = max(6.0, config.timeoutSeconds + 6.0)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(cleanKey)", forHTTPHeaderField: "Authorization")

        let systemPrompt = buildSystemPrompt(for: text, config: config)

        var body: [String: Any] = [
            "model": config.model.trimmingCharacters(in: .whitespacesAndNewlines),
            "stream": true,
            "temperature": 0.1,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": text]
            ]
        ]

        if config.kind == .zhipu && config.disableThinking && shouldSendZhipuThinkingToggle(model: config.model) {
            body["thinking"] = ["type": "disabled"]
        }

        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let startClock = ContinuousClock.now

        // Enforce strict first-byte / header timeout using structured racing
        let (bytes, response) = try await fetchBytesWithTimeout(request: request, timeout: config.timeoutSeconds)

        guard let http = response as? HTTPURLResponse else {
            throw TranslationEngineError.emptyResponse
        }

        if !(200...299).contains(http.statusCode) {
            var errChunks: [UInt8] = []
            for try await b in bytes {
                errChunks.append(b)
                if errChunks.count >= 512 { break }
            }
            let detail = String(bytes: errChunks, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw TranslationEngineError.httpError(http.statusCode, String(detail.prefix(160)))
        }

        var accumulated = ""
        var rawNonSSE = ""
        var ttftMs: Double = -1

        for try await line in bytes.lines {
            try Task.checkCancellation()
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }

            if trimmed.hasPrefix("data:") {
                let payload = trimmed.dropFirst(5).trimmingCharacters(in: .whitespaces)
                if payload == "[DONE]" { break }
                if let piece = extractDeltaContent(from: payload), !piece.isEmpty {
                    if ttftMs < 0 {
                        ttftMs = elapsedMs(since: startClock)
                    }
                    accumulated += piece
                    onPartial(accumulated)
                }
            } else {
                rawNonSSE += trimmed
            }
        }

        // Fallback if endpoint returned a plain JSON response instead of SSE stream
        if accumulated.isEmpty, !rawNonSSE.isEmpty,
           let plain = extractNonStreamContent(from: rawNonSSE), !plain.isEmpty {
            accumulated = plain
            if ttftMs < 0 { ttftMs = elapsedMs(since: startClock) }
            onPartial(accumulated)
        }

        let finalText = accumulated.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !finalText.isEmpty else {
            throw TranslationEngineError.emptyResponse
        }

        let totalMs = elapsedMs(since: startClock)
        return (finalText, ttftMs < 0 ? totalMs : ttftMs, totalMs)
    }

    private func fetchBytesWithTimeout(
        request: URLRequest,
        timeout: Double
    ) async throws -> (URLSession.AsyncBytes, URLResponse) {
        let session = self.session
        return try await withThrowingTaskGroup(of: (URLSession.AsyncBytes, URLResponse).self) { group in
            group.addTask {
                try await session.bytes(for: request)
            }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(max(0.8, timeout) * 1_000_000_000))
                throw TranslationEngineError.timedOut
            }
            guard let first = try await group.next() else {
                throw TranslationEngineError.timedOut
            }
            group.cancelAll()
            return first
        }
    }

    private func buildSystemPrompt(for text: String, config: OnlineRequestConfig) -> String {
        guard config.preferCSDomain else {
            return "Translate the user's \(config.sourceName) text into natural, accurate \(config.targetName). Output ONLY the translation without explanations or extra quotes."
        }

        // Detect single word or short 1-3 word technical term (e.g. "segment", "race condition", "backpressure")
        let words = text.split(whereSeparator: { $0.isWhitespace })
        let isShortTerm = words.count <= 3 && text.count <= 40 && !text.contains("\n") && !text.hasSuffix(".")

        if isShortTerm {
            return "You are a senior computer science & software engineering bilingual translator. Interpret the user's \(config.sourceName) term strictly with Computer Science / OS / Networking / Software Engineering semantics first (e.g. 'segment' -> 内存段/报文段/分段, 'thread' -> 线程, 'flush' -> 刷新缓冲区, 'handle' -> 句柄). Translate into \(config.targetName) concisely in one short line: give the standard CS Chinese term(s), followed by a very brief parenthetical CS clarification (<= 25 Chinese chars) if helpful. No markdown, no extra chatter."
        } else {
            return "You are a senior computer science & software engineering bilingual translator. Translate the user's \(config.sourceName) text into natural, accurate technical \(config.targetName). Prefer standard CS/programming terminology (e.g. segment -> 段/内存段/报文段, race condition -> 竞态条件, hydrate -> 水合/数据初始化, daemon -> 守护进程, flush -> 刷新缓冲区). Preserve code identifiers, API/method names (like .map, undefined, Hook), and variable names intact when appropriate. Output ONLY the translation without explanations or extra quotes."
        }
    }

    private func normalizeChatCompletionsURL(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasSuffix("/chat/completions") {
            return trimmed
        }
        if trimmed.hasSuffix("/") {
            return trimmed + "chat/completions"
        }
        if trimmed.hasSuffix("/v1") || trimmed.hasSuffix("/v4") {
            return trimmed + "/chat/completions"
        }
        return trimmed
    }

    private func shouldSendZhipuThinkingToggle(model: String) -> Bool {
        let m = model.lowercased()
        return m.contains("glm-4.5")
            || m.contains("glm-4.6")
            || m.contains("glm-4.7")
            || m.contains("glm-5")
            || m.contains("z1")
    }

    private func extractDeltaContent(from jsonString: String) -> String? {
        guard let data = jsonString.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = obj["choices"] as? [[String: Any]],
              let first = choices.first else {
            return nil
        }
        if let delta = first["delta"] as? [String: Any],
           let content = delta["content"] as? String {
            return content
        }
        if let msg = first["message"] as? [String: Any],
           let content = msg["content"] as? String {
            return content
        }
        return nil
    }

    private func extractNonStreamContent(from jsonString: String) -> String? {
        guard let data = jsonString.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = obj["choices"] as? [[String: Any]],
              let first = choices.first,
              let msg = first["message"] as? [String: Any],
              let content = msg["content"] as? String else {
            return nil
        }
        return content
    }

    private func elapsedMs(since start: ContinuousClock.Instant) -> Double {
        let dt = ContinuousClock.now - start
        return Double(dt.components.seconds) * 1000.0 + Double(dt.components.attoseconds) / 1e15
    }
}

/// Simple bounded LRU cache for instant repeated translations.
final class TranslationMemoryCache {
    struct Entry {
        let text: String
        let badge: EngineBadge
    }

    private var storage: [String: Entry] = [:]
    private var order: [String] = []
    private let capacity: Int

    init(capacity: Int = 200) {
        self.capacity = capacity
    }

    func get(_ key: String) -> Entry? {
        guard let val = storage[key] else { return nil }
        if let idx = order.firstIndex(of: key) {
            order.remove(at: idx)
            order.append(key)
        }
        return val
    }

    func set(_ key: String, value: Entry) {
        if storage[key] != nil, let idx = order.firstIndex(of: key) {
            order.remove(at: idx)
        }
        storage[key] = value
        order.append(key)
        if order.count > capacity {
            let oldest = order.removeFirst()
            storage.removeValue(forKey: oldest)
        }
    }

    func clear() {
        storage.removeAll()
        order.removeAll()
    }
}

@MainActor
final class TranslationCoordinator {
    let appleTranslator = AppleOfflineTranslator()
    private let cache = TranslationMemoryCache(capacity: 200)
    private var activeTask: Task<Void, Never>?

    func cancelActive() {
        activeTask?.cancel()
        activeTask = nil
    }

    func translate(
        selection: PreparedSelection,
        settings: AppSettings,
        hudModel: HUDViewModel,
        onContentUpdated: @escaping () -> Void
    ) {
        cancelActive()

        let src = settings.sourceLanguage
        let tgt = settings.targetLanguage
        let engineKind = settings.engineKind
        let autoFallback = settings.autoFallbackToOffline
        let preferCS = settings.preferCSDomain

        let onlineConfig: OnlineRequestConfig? = buildOnlineConfig(settings: settings)
        let shouldTryOnline = (engineKind != .offlineOnly) && (onlineConfig != nil) && NetworkMonitor.shared.isConnected

        let cacheScope: String
        if shouldTryOnline, let cfg = onlineConfig {
            cacheScope = "\(cfg.kind.rawValue):\(cfg.model):cs=\(preferCS)"
        } else {
            cacheScope = "apple-offline:cs=\(preferCS)"
        }
        let cacheKey = "\(cacheScope)|\(src.localeIdentifier)->\(tgt.localeIdentifier)|\(selection.text)"

        // Populate initial HUD state
        hudModel.sourceText = selection.text
        hudModel.wasTruncated = selection.wasTruncated
        hudModel.showSourcePreview = settings.showSourcePreview
        hudModel.errorMessage = nil
        hudModel.copiedFeedback = false

        // 0ms cache hit
        if let cached = cache.get(cacheKey) {
            hudModel.translatedText = cached.text
            hudModel.badge = cached.badge
            hudModel.isLoading = false
            hudModel.isStreaming = false
            hudModel.elapsedSeconds = 0.0
            onContentUpdated()
            return
        }

        hudModel.translatedText = ""
        hudModel.elapsedSeconds = nil
        hudModel.isLoading = true
        hudModel.isStreaming = false

        if shouldTryOnline, let cfg = onlineConfig {
            hudModel.badge = (cfg.kind == .zhipu) ? .zhipu(cfg.model) : .openai(cfg.model)
        } else if engineKind != .offlineOnly && !NetworkMonitor.shared.isConnected {
            hudModel.badge = .appleFallback("离线")
        } else if engineKind != .offlineOnly && onlineConfig == nil {
            hudModel.badge = .appleFallback("未填Key")
        } else {
            hudModel.badge = .appleOffline
        }
        onContentUpdated()

        let startClock = ContinuousClock.now

        activeTask = Task { [weak self] in
            guard let self else { return }

            if shouldTryOnline, let cfg = onlineConfig {
                do {
                    let result = try await OpenAIStreamingTranslator.shared.streamTranslate(
                        text: selection.text,
                        config: cfg
                    ) { partial in
                        Task { @MainActor in
                            guard !Task.isCancelled else { return }
                            hudModel.isLoading = false
                            hudModel.isStreaming = true
                            hudModel.translatedText = partial
                            onContentUpdated()
                        }
                    }

                    guard !Task.isCancelled else { return }
                    let badge: EngineBadge = (cfg.kind == .zhipu) ? .zhipu(cfg.model) : .openai(cfg.model)
                    hudModel.translatedText = result.text
                    hudModel.badge = badge
                    hudModel.isLoading = false
                    hudModel.isStreaming = false
                    hudModel.elapsedSeconds = result.totalMs / 1000.0
                    self.cache.set(cacheKey, value: .init(text: result.text, badge: badge))
                    onContentUpdated()
                    return
                } catch is CancellationError {
                    return
                } catch {
                    guard !Task.isCancelled else { return }
                    if !autoFallback {
                        hudModel.isLoading = false
                        hudModel.isStreaming = false
                        hudModel.errorMessage = error.localizedDescription
                        onContentUpdated()
                        return
                    }
                    // Seamless automatic fallback to Apple offline translation
                    let reason: String
                    if case TranslationEngineError.timedOut = error {
                        reason = "超时回退"
                    } else {
                        reason = "异常回退"
                    }
                    await self.runAppleOffline(
                        text: selection.text,
                        src: src.localeIdentifier,
                        tgt: tgt.localeIdentifier,
                        preferCS: preferCS,
                        badge: .appleFallback(reason),
                        cacheKey: "apple-offline:cs=\(preferCS)|\(src.localeIdentifier)->\(tgt.localeIdentifier)|\(selection.text)",
                        startClock: startClock,
                        hudModel: hudModel,
                        onContentUpdated: onContentUpdated
                    )
                    return
                }
            }

            // Direct offline mode (forced offline, network disconnected, or no API key yet)
            let badge: EngineBadge
            if engineKind == .offlineOnly {
                badge = .appleOffline
            } else if !NetworkMonitor.shared.isConnected {
                badge = .appleFallback("已断网")
            } else {
                badge = .appleFallback("未填Key")
            }

            await self.runAppleOffline(
                text: selection.text,
                src: src.localeIdentifier,
                tgt: tgt.localeIdentifier,
                preferCS: preferCS,
                badge: badge,
                cacheKey: "apple-offline:cs=\(preferCS)|\(src.localeIdentifier)->\(tgt.localeIdentifier)|\(selection.text)",
                startClock: startClock,
                hudModel: hudModel,
                onContentUpdated: onContentUpdated
            )
        }
    }

    private func runAppleOffline(
        text: String,
        src: String,
        tgt: String,
        preferCS: Bool,
        badge: EngineBadge,
        cacheKey: String,
        startClock: ContinuousClock.Instant,
        hudModel: HUDViewModel,
        onContentUpdated: @escaping () -> Void
    ) async {
        // When CS terminology preference is enabled for EN -> ZH offline mode,
        // hit the built-in CS glossary first for ambiguous single terms like "segment", "thread", "flush", etc.
        if preferCS && src == "en" && tgt == "zh-Hans",
           let glossaryHit = CSTerminologyDictionary.lookupTerm(text) {
            let dt = ContinuousClock.now - startClock
            let secs = Double(dt.components.seconds) + Double(dt.components.attoseconds) / 1e18
            hudModel.translatedText = glossaryHit
            hudModel.badge = .csGlossaryOffline
            hudModel.isLoading = false
            hudModel.isStreaming = false
            hudModel.errorMessage = nil
            hudModel.elapsedSeconds = secs
            cache.set(cacheKey, value: .init(text: glossaryHit, badge: .csGlossaryOffline))
            onContentUpdated()
            return
        }

        do {
            var translated = try await appleTranslator.translate(text, source: src, target: tgt)
            guard !Task.isCancelled else { return }
            if preferCS && src == "en" && tgt == "zh-Hans" {
                translated = CSTerminologyDictionary.refineOfflineSentence(translated, original: text)
            }
            let dt = ContinuousClock.now - startClock
            let secs = Double(dt.components.seconds) + Double(dt.components.attoseconds) / 1e18

            hudModel.translatedText = translated
            hudModel.badge = badge
            hudModel.isLoading = false
            hudModel.isStreaming = false
            hudModel.errorMessage = nil
            hudModel.elapsedSeconds = secs
            cache.set(cacheKey, value: .init(text: translated, badge: badge))
            onContentUpdated()
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            hudModel.isLoading = false
            hudModel.isStreaming = false
            hudModel.badge = badge
            hudModel.errorMessage = error.localizedDescription
            onContentUpdated()
        }
    }

    func testOnlineConnection(settings: AppSettings) async throws -> OnlineTestResult {
        guard let cfg = buildOnlineConfig(settings: settings) else {
            throw TranslationEngineError.missingApiKey
        }
        let sample = "TypeError: Cannot read properties of undefined (reading 'map'). Let's not jump the gun until the dust settles."
        let res = try await OpenAIStreamingTranslator.shared.streamTranslate(
            text: sample,
            config: cfg,
            onPartial: { _ in }
        )
        return OnlineTestResult(translatedText: res.text, ttftMs: res.ttftMs, totalMs: res.totalMs)
    }

    private func buildOnlineConfig(settings: AppSettings) -> OnlineRequestConfig? {
        switch settings.engineKind {
        case .offlineOnly:
            return nil
        case .zhipu:
            let key = settings.zhipuApiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else { return nil }
            return OnlineRequestConfig(
                kind: .zhipu,
                baseURL: settings.zhipuBaseURL,
                apiKey: key,
                model: settings.zhipuModel,
                disableThinking: settings.zhipuDisableThinking,
                timeoutSeconds: settings.onlineTimeoutSeconds,
                sourceName: settings.sourceLanguage.promptName,
                targetName: settings.targetLanguage.promptName,
                preferCSDomain: settings.preferCSDomain
            )
        case .openai:
            let key = settings.openaiApiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else { return nil }
            return OnlineRequestConfig(
                kind: .openai,
                baseURL: settings.openaiBaseURL,
                apiKey: key,
                model: settings.openaiModel,
                disableThinking: false,
                timeoutSeconds: settings.onlineTimeoutSeconds,
                sourceName: settings.sourceLanguage.promptName,
                targetName: settings.targetLanguage.promptName,
                preferCSDomain: settings.preferCSDomain
            )
        }
    }
}
