import Foundation
import WebKit
import Observation
import Security

private func collectorDiagnostic(_ message: String) {
    try? FileHandle.standardError.write(contentsOf: Data((message + "\n").utf8))
}

// MARK: - Errors

enum GlowforgeError: LocalizedError {
    case notAuthenticated
    case invalidResponse
    case parseError
    case serverError(Int)

    var errorDescription: String? {
        switch self {
        case .notAuthenticated:   return "Please sign in to your Glowforge account"
        case .invalidResponse:    return "Invalid server response"
        case .parseError:         return "Failed to parse machine data"
        case .serverError(let c): return "Server error (\(c))"
        }
    }
}

// MARK: - Service

@Observable
@MainActor
final class GlowforgeService {
    var machines: [GlowforgeMachine] = []
    var isAuthenticated = false
    var isLoading = false
    var lastUpdated: Date?
    var errorMessage: String?

    let loginWindowController = LoginWindowController()
    private var pollingTask: Task<Void, Never>?

    init() {
        Task { await checkAuth() }
    }

    // MARK: - Public API

    func checkAuth() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let result = try await fetchMachinesFromAPI()
            machines = result
            collectorDiagnostic("Signed-in Glowforge poll returned \(result.count) machine records.")
            isAuthenticated = true
            let observedAt = Date()
            lastUpdated = observedAt
            await OperationsPrintFeed.publish(result, observedAt: observedAt)
            errorMessage = nil
            startPolling()
        } catch GlowforgeError.notAuthenticated {
            collectorDiagnostic("Glowforge sign-in is required for this user’s collector session.")
            isAuthenticated = false
            machines = []
            stopPolling()
        } catch {
            collectorDiagnostic("Glowforge polling failed: \(String(describing: type(of:error))).")
            errorMessage = error.localizedDescription
        }
    }

    func refresh() { Task { await checkAuth() } }

    func login() {
        loginWindowController.show { [weak self] in
            self?.didLogin()
        }
    }

    func didLogin() {
        Task { await checkAuth() }
    }

    func logout() async {
        stopPolling()
        await WKWebsiteDataStore.default().removeData(
            ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
            modifiedSince: .distantPast
        )
        machines = []
        isAuthenticated = false
        lastUpdated = nil
    }

    // MARK: - Private

    private func fetchMachinesFromAPI() async throws -> [GlowforgeMachine] {
        // Bridge WKWebView session cookies into URLSession so the login
        // credentials established in the web view carry over to API calls.
        let wkCookies = await WKWebsiteDataStore.default().httpCookieStore.allCookies()
        for cookie in wkCookies { HTTPCookieStorage.shared.setCookie(cookie) }

        let url = URL(string: "https://app.glowforge.com/api/users/machines")!
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let cookies = HTTPCookieStorage.shared.cookies(for: url) ?? []
        HTTPCookie.requestHeaderFields(with: cookies).forEach { k, v in
            request.setValue(v, forHTTPHeaderField: k)
        }

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let http = response as? HTTPURLResponse else {
            throw GlowforgeError.invalidResponse
        }
        if http.statusCode == 401 || http.statusCode == 403 {
            throw GlowforgeError.notAuthenticated
        }
        guard http.statusCode == 200 else {
            throw GlowforgeError.serverError(http.statusCode)
        }

        let decoder = JSONDecoder()

        // Primary: { "machines": [...], "prints": [...] }
        if let response = try? decoder.decode(MachinesResponse.self, from: data),
           let machines = response.machines, !machines.isEmpty {
            return machines
        }

        // Fallback: bare array of machines
        if let list = try? decoder.decode([GlowforgeMachine].self, from: data) { return list }

        throw GlowforgeError.parseError
    }

    private func startPolling() {
        stopPolling()
        pollingTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled else { break }
                await checkAuth()
            }
        }
    }

    private func stopPolling() {
        pollingTask?.cancel()
        pollingTask = nil
    }
}


/// Reuses the signed-in vendor data. Only machine telemetry leaves this app.
@MainActor
private enum OperationsPrintFeed {
    // The Studio display expires telemetry at 90 seconds. At a 30-second poll
    // cadence, the next unchanged report is normally sent after 60 seconds.
    private static var lastIdleReport: [String: (state: String, at: Date)] = [:]
    private static var legacyPausedUntil = Date.distantPast
    static let endpoint = URL(string: "https://iqfhvwzmpgrorsbpbenx.supabase.co/functions/v1/print-telemetry")!
    static let machineIDs = ["cito":"cito", "gueroforge":"gueroforge", "pedroforge":"pedroforge"]

    private static func credential() -> String? {
        if let configured = ProcessInfo.processInfo.environment["MARO_GLOWFORGE_PRINT_FEED_KEY"], !configured.isEmpty {
            return configured
        }
        let query: [String:Any] = [kSecClass as String:kSecClassGenericPassword,
            kSecAttrService as String:"com.maroatlas.operations.glowforge-feed",
            kSecAttrAccount as String:NSUserName(),kSecReturnData as String:true,kSecMatchLimit as String:kSecMatchLimitOne]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary,&result)==errSecSuccess, let data = result as? Data else { return nil }
        return String(data:data,encoding:.utf8)
    }

    static func publish(_ machines: [GlowforgeMachine], observedAt: Date) async {
        guard Date() >= legacyPausedUntil else { return }
        guard let secret = credential() else { collectorDiagnostic("Operations credential is unavailable."); return }
        let groups = Dictionary(grouping:machines,by:{ $0.displayName.lowercased() })
        let timestamp = ISO8601DateFormatter().string(from:observedAt)
        let session = URLSession(configuration:.ephemeral)
        defer { session.finishTasksAndInvalidate() }
        for (name,id) in machineIDs {
            if Date() < legacyPausedUntil { break }
            guard let matches = groups[name], matches.count==1, let machine = matches.first else { continue }
            let state: String
            switch machine.machineState {
            case .idle: state="available"
            case .ready: state="preparing"
            case .printing: state="printing"
            case .paused: state="paused"
            case .cooling: state="cooling"
            case .calibrating: state="preparing"
            case .offline: state="offline"
            case .unknown: state="unknown"
            }
            let title = machine.printTitle ?? ""
            let marker = title.range(of:"^OpsPrint [a-f0-9-]{36}$",options:[.regularExpression,.caseInsensitive]).flatMap { _ in
                UUID(uuidString:String(title.dropFirst("OpsPrint ".count)))?.uuidString.lowercased()
            }
            var observation: [String:Any] = ["type":"observation","machine":id,"state":state,"observed_at":timestamp]
            if state == "offline" { observation["offline_confirmed"] = true }
            // The identifier is enough to correlate our own design. Private customer titles stay on this Mac.
            if let marker { observation["preparation_key"] = marker }
            if ["printing","paused"].contains(state), let duration=machine.secondsRemaining(at:observedAt),
               duration.isFinite, duration>=0, duration<=86_400 {
                observation["remaining_seconds"] = Int(duration.rounded(.up))
                observation["remaining_kind"] = machine.activity?.effectiveTimeRemaining != nil ? "reported" : "estimated"
            }
            let idle = marker == nil && ["available", "offline", "unknown"].contains(state)
            if idle, let last = lastIdleReport[id], last.state == state {
                let age = observedAt.timeIntervalSince(last.at)
                if age >= 0 && age < 50 { continue }
            }
            lastIdleReport.removeValue(forKey: id)
            if await post(observation, secret: secret, session: session), idle {
                lastIdleReport[id] = (state, observedAt)
            }
            if Date() < legacyPausedUntil { break }
            if state=="preparing",let marker,let estimate=machine.activity?.effectiveDuration,
               estimate.isFinite,estimate>=1,estimate<=86_400 {
                await post(["type":"estimate","machine":id,"preparation_key":marker,"seconds":Int(estimate.rounded(.up))],
                    secret:secret,session:session)
            }
        }
    }

    @discardableResult
    private static func post(_ message: [String:Any], secret: String, session: URLSession) async -> Bool {
        guard let bytes = try? JSONSerialization.data(withJSONObject:message) else { return false }
        var request = URLRequest(url:endpoint)
        request.httpMethod = "POST"; request.httpBody = bytes; request.timeoutInterval = 8
        request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        request.setValue("glowforge",forHTTPHeaderField:"x-print-source")
        request.setValue("Bearer "+secret,forHTTPHeaderField:"Authorization")
        do {
            let (_,response) = try await session.data(for:request)
            guard let http = response as? HTTPURLResponse else { return false }
            if http.statusCode == 204 {
                legacyPausedUntil = Date().addingTimeInterval(6 * 60 * 60)
                return false
            }
            if !(200..<300).contains(http.statusCode) {
                collectorDiagnostic("Operations rejected a collector event with HTTP \(http.statusCode).")
                return false
            }
            return true
        } catch {
            collectorDiagnostic("The Operations collector endpoint could not be reached.")
            return false
        }
    }
}
