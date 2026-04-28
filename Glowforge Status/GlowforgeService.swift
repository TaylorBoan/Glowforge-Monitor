import Foundation
import WebKit
import Observation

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
        isLoading = true
        defer { isLoading = false }
        do {
            let result = try await fetchMachinesFromAPI()
            machines = result
            isAuthenticated = true
            lastUpdated = Date()
            errorMessage = nil
            startPolling()
        } catch GlowforgeError.notAuthenticated {
            isAuthenticated = false
            machines = []
            stopPolling()
        } catch {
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
