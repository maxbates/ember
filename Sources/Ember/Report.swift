import AppKit
import EmberCore

/// Keeps `History` on disk, so that it's still there after quitting and reopening Ember.
@MainActor
enum Log {
    private(set) static var history = load()
    private static var saving: Timer?

    static func user(_ subject: String, _ text: String) { add(.user, subject, text) }
    static func system(_ subject: String, _ text: String) { add(.system, subject, text) }

    private static func add(_ kind: History.Kind, _ subject: String, _ text: String) {
        history.add(kind, subject, text)
        guard saving == nil else { return }
        let timer = Timer(timeInterval: 2, repeats: false) { _ in MainActor.assumeIsolated { save() } }
        RunLoop.main.add(timer, forMode: .common)
        saving = timer
    }

    static func save() {
        saving?.invalidate()
        saving = nil
        guard let file, let data = try? JSONEncoder().encode(history) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }

    private static var file: URL? {
        guard let id = Bundle.main.bundleIdentifier else { return nil }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent(id).appendingPathComponent("history.json")
    }

    private static func load() -> History {
        guard let file, let data = try? Data(contentsOf: file) else { return History() }
        return (try? JSONDecoder().decode(History.self, from: data)) ?? History()
    }
}

/// A new GitHub issue in the browser with the details filled in. Nothing is sent until the user submits
/// it there. It has no place or sun times, since issues are public.
enum Report {
    /// Past about 5,800, GitHub loses the text for someone who has to sign in first. Past 7,000 it fails.
    private static let longest = 5500

    static func url(details: String, history: [String]) -> URL? {
        for n in stride(from: history.count, through: 0, by: -1) {
            let body = """
            **What went wrong?**


            **What did you expect?**


            ---
            Ember filled in the rest. This issue is public, so remove anything you don't want to share.

            ```
            \(details)

            Last actions, newest at the bottom:
            \(history.suffix(n).joined(separator: "\n"))
            ```
            """
            guard let encoded = body.addingPercentEncoding(withAllowedCharacters: unreserved) else { return nil }
            let link = "https://github.com/maxbates/ember/issues/new?body=" + encoded
            if link.count <= longest { return URL(string: link) }
        }
        return nil
    }

    private static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    static var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        return "Ember \(v), macOS \(ProcessInfo.processInfo.operatingSystemVersionString), \(model)"
    }

    private static var model: String {
        var size = 0
        guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0, size > 0 else { return "Mac" }
        var name = [CChar](repeating: 0, count: size)
        sysctlbyname("hw.model", &name, &size, nil, 0)
        return String(cString: name)
    }
}

extension Look {
    var summary: String { String(format: "warmth %.2f, shift %.2f, white %.2f", position, shift, white) }
}
