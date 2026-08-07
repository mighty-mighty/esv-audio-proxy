// Shared between the app and the widget extension.
// Add this file to BOTH targets in Xcode (File Inspector → Target Membership).

import Foundation

enum AppGroup {
    // Must match the App Group you enable on both targets in
    // Signing & Capabilities. Change "com.mightymighty" if you use a
    // different bundle prefix.
    static let id = "group.com.mightymighty.balances"
    static var defaults: UserDefaults { UserDefaults(suiteName: id) ?? .standard }
}

struct Settings {
    static var serverURL: String {
        get { AppGroup.defaults.string(forKey: "serverURL") ?? "" }
        set { AppGroup.defaults.set(newValue, forKey: "serverURL") }
    }
    static var apiKey: String {
        get { AppGroup.defaults.string(forKey: "apiKey") ?? "" }
        set { AppGroup.defaults.set(newValue, forKey: "apiKey") }
    }
    static var isConfigured: Bool { !serverURL.isEmpty && !apiKey.isEmpty }
}

struct Account: Codable, Identifiable, Hashable {
    let name: String
    let mask: String
    let type: String
    let subtype: String
    let available: Double?
    let current: Double?
    let currency: String

    var id: String { "\(name)-\(mask)" }

    // For deposit accounts show what's spendable; for loans/credit show what's owed.
    var displayBalance: Double? { available ?? current }

    var formattedBalance: String {
        guard let value = displayBalance else { return "—" }
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currency
        return formatter.string(from: NSNumber(value: value)) ?? "—"
    }
}

struct BalancesResponse: Codable {
    let accounts: [Account]
    let fetchedAt: String

    enum CodingKeys: String, CodingKey {
        case accounts
        case fetchedAt = "fetched_at"
    }

    var fetchedDate: Date? {
        ISO8601DateFormatter.flexible.date(from: fetchedAt)
    }
}

extension ISO8601DateFormatter {
    static let flexible: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
}

enum BalanceClientError: LocalizedError {
    case notConfigured
    case badURL
    case server(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured: return "Open the app and enter your server URL and key."
        case .badURL: return "The server URL doesn't look valid."
        case .server(let message): return message
        }
    }
}

enum BalanceClient {
    static func fetchBalances(fresh: Bool = false) async throws -> BalancesResponse {
        guard Settings.isConfigured else { throw BalanceClientError.notConfigured }
        var base = Settings.serverURL
        if base.hasSuffix("/") { base.removeLast() }
        guard var components = URLComponents(string: "\(base)/balances") else {
            throw BalanceClientError.badURL
        }
        components.queryItems = [URLQueryItem(name: "key", value: Settings.apiKey)]
        if fresh { components.queryItems?.append(URLQueryItem(name: "fresh", value: "1")) }
        guard let url = components.url else { throw BalanceClientError.badURL }

        let (data, response) = try await URLSession.shared.data(from: url)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw BalanceClientError.server("Server error: \(body.prefix(200))")
        }
        return try JSONDecoder().decode(BalancesResponse.self, from: data)
    }
}
