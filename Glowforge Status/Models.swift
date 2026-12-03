import SwiftUI

// MARK: - Top-level API response

struct MachinesResponse: Decodable {
    let machines: [GlowforgeMachine]?
    let prints: [GlowforgePrint]?
}

// MARK: - Machine

struct GlowforgeMachine: Decodable, Identifiable {
    let serial: String
    private let displayNameRaw: String?
    let activity: MachineActivity?
    /// Pinned at decode time so the UI can always compute `finishDate - now`.
    let estimatedFinishDate: Date?

    var id: String { serial }

    enum CodingKeys: String, CodingKey {
        case serial
        case displayNameRaw = "display_name"
        case activity
        // estimatedFinishDate is NOT in JSON — computed below
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        serial          = try c.decode(String.self,           forKey: .serial)
        displayNameRaw  = try c.decodeIfPresent(String.self,  forKey: .displayNameRaw)
        activity        = try c.decodeIfPresent(MachineActivity.self, forKey: .activity)

        if let tr = activity?.effectiveTimeRemaining, tr > 0 {
            estimatedFinishDate = Date().addingTimeInterval(tr)
        } else {
            estimatedFinishDate = nil
        }
    }

    // MARK: UI-facing computed properties

    var displayName: String { displayNameRaw ?? serial }

    var machineState: MachineState {
        let status = activity?.status?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let state = activity?.state?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let s = (status.isEmpty ? state : status).lowercased()
        switch s {
        case "printing", "printing_slice": return .printing
        case "idle":        return .idle
        case "ready":       return .ready
        case "paused":      return .paused
        case "cooling":     return .cooling
        case "calibrating": return .calibrating
        case "offline":     return .offline
        default:            return .unknown
        }
    }

    func secondsRemaining(at now: Date = Date()) -> Double? {
        if let finish = estimatedFinishDate {
            return max(0, finish.timeIntervalSince(now))
        }
        // Fallback: derive from duration + started_at when time_remaining was absent
        if let dur = activity?.effectiveDuration,
           let startStr = activity?.effectiveStartedAt,
           let start = ISO8601DateFormatter().date(from: startStr) {
            return max(0, dur - now.timeIntervalSince(start))
        }
        return nil
    }

    func printProgress(at now: Date = Date()) -> Double? {
        guard let remaining = secondsRemaining(at: now),
              let duration = activity?.effectiveDuration, duration > 0 else { return nil }
        return max(0, min(1, (duration - remaining) / duration))
    }

    func timeRemainingText(at now: Date = Date()) -> String {
        guard let seconds = secondsRemaining(at: now), seconds > 0 else {
            return machineState.displayText
        }
        let total = Int(seconds)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 { return "\(h)h \(m)m \(s)s" }
        if m > 0 { return "\(m)m \(s)s" }
        return "\(s)s"
    }

    var printTitle: String? { activity?.title }
}

// MARK: - Activity (nested inside each machine)

struct MachineActivity: Decodable {
    let type: String?
    let status: String?
    let state: String?
    let timeRemaining: Double?
    let duration: Double?
    let startedAt: String?
    let title: String?
    let currentSlice: CurrentSlice?

    enum CodingKeys: String, CodingKey {
        case type
        case status
        case state
        case timeRemaining = "time_remaining"
        case duration
        case startedAt = "started_at"
        case title
        case currentSlice = "current_slice"
    }

    var isPassthrough: Bool { type == "passthrough_print" }

    var effectiveTimeRemaining: Double? {
        isPassthrough ? currentSlice?.print?.timeRemaining : timeRemaining
    }

    var effectiveDuration: Double? {
        isPassthrough ? currentSlice?.print?.duration : duration
    }

    var effectiveStartedAt: String? {
        isPassthrough ? currentSlice?.print?.startedAt : startedAt
    }
}

// MARK: - Passthrough slice data

struct CurrentSlice: Decodable {
    let print: SlicePrint?
}

struct SlicePrint: Decodable {
    let status: String?
    let duration: Double?
    let timeRemaining: Double?
    let startedAt: String?

    enum CodingKeys: String, CodingKey {
        case status
        case duration
        case timeRemaining = "time_remaining"
        case startedAt = "started_at"
    }
}

// MARK: - Top-level prints array (fallback / supplementary)

struct GlowforgePrint: Decodable {
    let id: Int?            // integer in JSON, not a string
    let machineSerial: String?
    let status: String?
    let timeRemaining: Double?
    let duration: Double?
    let startedAt: String?
    let title: String?

    enum CodingKeys: String, CodingKey {
        case id
        case machineSerial = "machine_serial"
        case status
        case timeRemaining = "time_remaining"
        case duration
        case startedAt = "started_at"
        case title
    }
}

// MARK: - Machine state

enum MachineState {
    case idle, ready, printing, paused, cooling, calibrating, offline, unknown

    var displayText: String {
        switch self {
        case .idle:         return "Idle"
        case .ready:        return "Ready"
        case .printing:     return "Printing"
        case .paused:       return "Paused"
        case .cooling:      return "Cooling"
        case .calibrating:  return "Calibrating"
        case .offline:      return "Offline"
        case .unknown:      return "Unknown"
        }
    }

    var color: Color {
        switch self {
        case .idle, .ready:                     return .green
        case .printing, .cooling, .calibrating: return Color(red: 17.0/255, green: 161.0/255, blue: 186.0/255)
        case .paused:                           return .yellow
        case .offline, .unknown:                return Color(white: 0.45)
        }
    }
}
