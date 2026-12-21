import Foundation

/// The AWS power switch from cloud/aws/saykey-gpu.yaml: a Lambda Function URL
/// plus its bearer token. The phone never holds AWS keys; this switch can only
/// start, stop or report the one recognition server.
struct AWSPowerSwitch: Codable, Equatable {
    let url: String
    let token: String

    init?(url: String, token: String) {
        let url = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parsed = URL(string: url), parsed.scheme == "https", let host = parsed.host,
              host.hasSuffix(".on.aws"), parsed.user == nil, parsed.password == nil,
              token.count >= 20, BridgeClient.isValidToken(token) else { return nil }
        self.url = url
        self.token = token
    }
}

struct AWSPowerStatus: Decodable, Equatable {
    var state: String
    var running_hours: Double?
    var max_hours: Double?
    var error: String?

    var title: String {
        switch state {
        case "running": return "已开机" + (running_hours.map { String(format: " · 已开 %.1f 小时", $0) } ?? "")
        case "pending": return "正在开机"
        case "stopping": return "正在关机"
        case "stopped": return "已关机（不计机器费）"
        default: return state
        }
    }
}

enum AWSPowerClient {
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        return URLSession(configuration: configuration)
    }()

    /// action: "status", "start" or "stop". Completion runs on the main queue.
    static func send(_ power: AWSPowerSwitch, action: String,
                     completion: @escaping (Result<AWSPowerStatus, Error>) -> Void) {
        guard let url = URL(string: power.url) else { completion(.failure(BridgeError.invalidAddress)); return }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("Bearer \(power.token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["action": action])
        session.dataTask(with: request) { data, response, error in
            let result: Result<AWSPowerStatus, Error>
            if let error { result = .failure(error) }
            else if let data, let reply = try? JSONDecoder().decode(AWSPowerStatus.self, from: data) {
                if let message = reply.error {
                    result = .failure(BridgeError.message((response as? HTTPURLResponse)?.statusCode == 401
                        ? "开机开关密码不对" : message))
                } else { result = .success(reply) }
            } else {
                result = .failure(BridgeError.server((response as? HTTPURLResponse)?.statusCode ?? 0))
            }
            DispatchQueue.main.async { completion(result) }
        }.resume()
    }
}

/// Remembers, across launches, that auto-fallback moved to AWS, so the app
/// switches AWS off itself once the home computer answers again.
enum AWSFallbackState {
    private static let key = "aws.fallbackInUse"
    static var inUse: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}

/// Which server the next voice session should use when auto-fallback is on:
/// the home computer whenever it answers, otherwise AWS.
enum BridgeRoute {
    static func target(autoFallback: Bool, hasHome: Bool, hasAWS: Bool,
                       selected: BridgeTarget, homeReachable: Bool) -> BridgeTarget {
        guard autoFallback, hasHome, hasAWS else { return selected }
        return homeReachable ? .home : .aws
    }
}
