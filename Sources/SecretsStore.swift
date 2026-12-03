import Foundation

/// Secure local storage for API keys in ~/Library/Application Support/GlanceTranslate/secrets.json (chmod 0600).
/// Using an owner-only local file avoids repeated macOS Keychain authorization popups on ad-hoc signed local builds.
final class SecretsStore {
    static let shared = SecretsStore()

    private struct SecretsPayload: Codable {
        var zhipuApiKey: String = ""
        var openaiApiKey: String = ""
    }

    private let fileURL: URL
    private let lock = NSLock()

    private init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let dir = appSupport.appendingPathComponent("GlanceTranslate", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.fileURL = dir.appendingPathComponent("secrets.json")
    }

    private func readPayload() -> SecretsPayload {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode(SecretsPayload.self, from: data) else {
            return SecretsPayload()
        }
        return decoded
    }

    private func writePayload(_ payload: SecretsPayload) {
        guard let data = try? JSONEncoder().encode(payload) else { return }
        try? data.write(to: fileURL, options: [.atomic])
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }

    var zhipuApiKey: String {
        get {
            lock.lock(); defer { lock.unlock() }
            return readPayload().zhipuApiKey
        }
        set {
            lock.lock(); defer { lock.unlock() }
            var p = readPayload()
            p.zhipuApiKey = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            writePayload(p)
        }
    }

    var openaiApiKey: String {
        get {
            lock.lock(); defer { lock.unlock() }
            return readPayload().openaiApiKey
        }
        set {
            lock.lock(); defer { lock.unlock() }
            var p = readPayload()
            p.openaiApiKey = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            writePayload(p)
        }
    }
}
