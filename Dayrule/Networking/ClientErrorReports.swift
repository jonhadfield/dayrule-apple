import Foundation

/// Fire-and-forget client crash reports → `POST /api/v1/errors`
/// (web PLAN decision 10; native decision 77). Message and stack only;
/// never tokens, bodies, or decrypted content. Fail open.
enum ClientErrorReports {
    static let maxMessage = 2 << 10 // 2 KiB (matches server)
    static let maxStack = 12 << 10 // 12 KiB
    static let maxRelease = 128

    private final class Gate: @unchecked Sendable {
        let lock = NSLock()
        var installed = false
        let session: URLSession = {
            let config = URLSessionConfiguration.ephemeral
            config.urlCache = nil
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            config.timeoutIntervalForRequest = 8
            config.timeoutIntervalForResource = 8
            return URLSession(configuration: config)
        }()
    }

    private static let gate = Gate()

    /// Install once at launch. Captures uncaught Objective-C exceptions;
    /// Swift `fatalError` / signals are not covered (same residual as web's
    /// window handlers vs process crashes).
    static func install() {
        gate.lock.lock()
        defer { gate.lock.unlock() }
        guard !gate.installed else { return }
        gate.installed = true
        NSSetUncaughtExceptionHandler(ClientErrorReports.handleUncaughtException)
    }

    private static let handleUncaughtException: @convention(c) (NSException) -> Void = { exception in
        let name = exception.name.rawValue
        let reason = exception.reason?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let message = reason.isEmpty ? name : "\(name): \(reason)"
        let stack = exception.callStackSymbols.joined(separator: "\n")
        ClientErrorReports.report(message: message, stack: stack)
    }

    /// Build id for the wire `release` field (clipped to server max).
    static var defaultRelease: String {
        var value = "\(ClientPlatform.kind)/\(BuildInfo.shortVersion) (\(BuildInfo.build))"
        if BuildInfo.gitCommit != "unknown" {
            value += " \(BuildInfo.gitCommit)"
        }
        return clip(value, maxRelease)
    }

    /// Post a report. Empty messages are skipped; network failures are ignored.
    static func report(message: String, stack: String? = nil, release: String? = nil) {
        let msg = clip(message.trimmingCharacters(in: .whitespacesAndNewlines), maxMessage)
        guard !msg.isEmpty else { return }
        let rel = clip((release ?? defaultRelease).trimmingCharacters(in: .whitespacesAndNewlines), maxRelease)
        var body: [String: String] = ["message": msg, "release": rel]
        if let stack {
            let clipped = clip(stack, maxStack)
            if !clipped.isEmpty { body["stack"] = clipped }
        }
        post(body: body)
    }

    /// Test seam: build the JSON object that would be posted (no network).
    static func payload(message: String, stack: String?, release: String) -> [String: String]? {
        let msg = clip(message.trimmingCharacters(in: .whitespacesAndNewlines), maxMessage)
        guard !msg.isEmpty else { return nil }
        var body: [String: String] = [
            "message": msg,
            "release": clip(release.trimmingCharacters(in: .whitespacesAndNewlines), maxRelease),
        ]
        if let stack {
            let clipped = clip(stack, maxStack)
            if !clipped.isEmpty { body["stack"] = clipped }
        }
        return body
    }

    static func clip(_ s: String, _ max: Int) -> String {
        guard s.count > max else { return s }
        let end = s.index(s.startIndex, offsetBy: max)
        return String(s[..<end])
    }

    private static func post(body: [String: String]) {
        guard let base = APIConfig.resolvedBaseURL(""),
              let url = URL(string: base.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/api/v1/errors"),
              let data = try? JSONSerialization.data(withJSONObject: body)
        else { return }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(
            ClientPlatform.clientHeader(build: BuildInfo.build),
            forHTTPHeaderField: "X-Dayrule-Client"
        )
        // No Bearer — same as an anonymous web report; never attach session
        // material from a crash path.
        req.httpBody = data
        gate.session.dataTask(with: req) { _, _, _ in }.resume()
    }
}
