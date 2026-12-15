import Darwin
import Foundation

// MARK: - Event model

func mirandroHistoryTimestamp(_ date: Date = Date()) -> String {
    MirandroSupportFiles.iso8601UTC(date)
}

func mirandroHistoryDate(from text: String) -> Date? {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    if let date = formatter.date(from: text) { return date }
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return formatter.date(from: text)
}

/// One line in `history/events.jsonl`. Unknown keys in old/new lines are
/// ignored by Codable; nil optionals are simply not written.
struct HistoryEvent: Codable, Equatable, Sendable {
    var t: String
    var type: String
    var mode: String?
    var address: String?
    var preset: String?
    var maxSize: Int?
    var bitrateMbps: Int?
    var maxFPS: Int?
    var app: String?
    var recording: Bool?
    var reason: String?
    var n: Int?
    var file: String?
    var durationSec: Double?
    var avgFps: Double?
    var avgPingMs: Double?
    var maxPingMs: Double?
    var skippedFrames: Int?
    var reconnectCount: Int?
    var estimatedMB: Double?
    var wifiIPv4: String?

    init(t: String = mirandroHistoryTimestamp(), type: String) {
        self.t = t
        self.type = type
    }

    var date: Date {
        mirandroHistoryDate(from: t) ?? .distantPast
    }
}

// MARK: - In-memory per-session sums

/// Running sums only — no per-sample storage. Filled from the existing
/// telemetry and latency probe completions and written once in session_end.
struct SessionStats {
    let startedAt: Date
    let mode: String
    let address: String?
    let config: SessionConfig
    let app: String?
    let recording: Bool
    var recordingFileName: String?
    var reconnectCount: Int

    private(set) var fpsSum: Double = 0
    private(set) var fpsCount = 0
    private(set) var pingSum: Double = 0
    private(set) var pingCount = 0
    private(set) var maxPingMs: Double?
    private(set) var skippedFramesTotal = 0
    private(set) var skippedFramesAvailable = false

    mutating func addTelemetry(_ telemetry: ScrcpyTelemetry) {
        if let fps = telemetry.fps {
            fpsSum += Double(fps)
            fpsCount += 1
            skippedFramesAvailable = true
        }
        if telemetry.skippedFrames > 0 {
            skippedFramesTotal += telemetry.skippedFrames
            skippedFramesAvailable = true
        }
    }

    mutating func addPing(_ milliseconds: Double) {
        guard milliseconds.isFinite, milliseconds >= 0 else { return }
        pingSum += milliseconds
        pingCount += 1
        if let current = maxPingMs {
            maxPingMs = max(current, milliseconds)
        } else {
            maxPingMs = milliseconds
        }
    }

    func summary(endReason: String, endedAt: Date) -> HistorySessionSummary {
        let duration = max(0, endedAt.timeIntervalSince(startedAt))
        let avgFps = fpsCount > 0 ? fpsSum / Double(fpsCount) : nil
        let avgPing = pingCount > 0 ? pingSum / Double(pingCount) : nil
        let bitrate = SessionStats.bitrateMbps(from: config.videoBitRate)
        let estimatedMB = bitrate * duration / 8
        return HistorySessionSummary(
            endReason: endReason,
            durationSec: SessionStats.round(duration, decimals: 1),
            avgFps: avgFps.map { SessionStats.round($0, decimals: 1) },
            avgPingMs: avgPing.map { SessionStats.round($0, decimals: 1) },
            maxPingMs: maxPingMs.map { SessionStats.round($0, decimals: 1) },
            skippedFrames: skippedFramesAvailable ? skippedFramesTotal : nil,
            reconnectCount: reconnectCount,
            estimatedMB: SessionStats.round(estimatedMB, decimals: 2)
        )
    }

    static func bitrateMbps(from raw: String) -> Double {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if text.hasSuffix("M"), let value = Double(text.dropLast()) { return max(0, value) }
        if text.hasSuffix("K"), let value = Double(text.dropLast()) { return max(0, value / 1000) }
        if let bits = Double(text) { return max(0, bits / 1_000_000) }
        return 0
    }

    static func round(_ value: Double, decimals: Int) -> Double {
        let factor = pow(10.0, Double(decimals))
        return (value * factor).rounded() / factor
    }
}

struct HistorySessionSummary {
    let endReason: String
    let durationSec: Double
    let avgFps: Double?
    let avgPingMs: Double?
    let maxPingMs: Double?
    let skippedFrames: Int?
    let reconnectCount: Int
    let estimatedMB: Double
}

// MARK: - JSONL store

@MainActor
final class MirandroHistoryStore {
    static let retentionSeconds: TimeInterval = 90 * 24 * 3600
    static let maxFileBytes = 5 * 1024 * 1024

    private(set) var events: [HistoryEvent] = []

    var eventsURL: URL {
        MirandroSupportFiles.directoryURL
            .appendingPathComponent("history", isDirectory: true)
            .appendingPathComponent("events.jsonl")
    }

    /// Trim on launch: keep only the last 90 days and at most 5 MB (newest
    /// whole lines win). Rewrites atomically with 0600 permissions.
    func trimOnLaunch(now: Date = Date()) {
        let url = eventsURL
        guard let data = try? Data(contentsOf: url) else {
            events = []
            return
        }

        let cutoff = now.addingTimeInterval(-Self.retentionSeconds)
        let decoder = JSONDecoder()
        let text = String(decoding: data, as: UTF8.self)
        var keptLines: [String] = []
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = String(rawLine)
            guard let lineData = line.data(using: .utf8),
                  let event = try? decoder.decode(HistoryEvent.self, from: lineData),
                  event.date >= cutoff else {
                continue
            }
            keptLines.append(line)
        }

        // Keep the newest lines that fit within 5 MB.
        let maxBytes = Self.maxFileBytes
        var usedBytes = 0
        var includedReversed: [String] = []
        for line in keptLines.reversed() {
            let lineBytes = line.utf8.count + 1
            if usedBytes + lineBytes > maxBytes { break }
            usedBytes += lineBytes
            includedReversed.append(line)
        }
        let finalLines = Array(includedReversed.reversed())
        var output = finalLines.joined(separator: "\n")
        if !output.isEmpty { output += "\n" }
        let outputData = Data(output.utf8)

        if outputData != data {
            try? MirandroSupportFiles.writePrivateAtomically(outputData, to: url)
        } else {
            _ = chmod(url.path, S_IRUSR | S_IWUSR)
        }

        events = finalLines.compactMap { line in
            guard let lineData = line.data(using: .utf8) else { return nil }
            return try? decoder.decode(HistoryEvent.self, from: lineData)
        }
    }

    func append(_ event: HistoryEvent) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard var data = try? encoder.encode(event) else { return }
        data.append(0x0A)

        let url = eventsURL
        do {
            try MirandroSupportFiles.ensurePrivateFile(at: url)
            let handle = try FileHandle(forWritingTo: url)
            try handle.seekToEnd()
            try handle.write(contentsOf: data)
            try handle.close()
            _ = chmod(url.path, S_IRUSR | S_IWUSR)
            events.append(event)
        } catch {
            // History is best-effort and must never affect a live session.
        }
    }

    func clear() {
        try? MirandroSupportFiles.writePrivateAtomically(Data(), to: eventsURL)
        events.removeAll()
    }
}

// MARK: - Sessions and analytics

enum HistoryExportRange: String, CaseIterable, Identifiable, Sendable {
    case sevenDays
    case thirtyDays
    case all

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sevenDays: return "7 days"
        case .thirtyDays: return "30 days"
        case .all: return "All"
        }
    }

    var cutoffDays: Int? {
        switch self {
        case .sevenDays: return 7
        case .thirtyDays: return 30
        case .all: return nil
        }
    }
}

struct HistorySession: Identifiable, Equatable, Sendable {
    let id: String
    let startedAt: Date
    let mode: String
    let address: String?
    let preset: String?
    let app: String?
    let recording: Bool
    let endReason: String?
    let durationSec: Double?
    let avgFps: Double?
    let avgPingMs: Double?
    let maxPingMs: Double?
    let skippedFrames: Int?
    let reconnectCount: Int?
    let estimatedMB: Double?

    var drops: Int { endReason == "drop" ? 1 : 0 }
}

private struct PendingHistorySession {
    let index: Int
    let startedAt: Date
    let mode: String
    let address: String?
    let preset: String?
    let app: String?
    let recording: Bool
}

enum MirandroHistoryAnalytics {
    static func sessions(from events: [HistoryEvent]) -> [HistorySession] {
        var result: [HistorySession] = []
        var pending: PendingHistorySession?

        for event in events {
            switch event.type {
            case "session_start":
                if let pending {
                    // A new start without an end: keep it as an unfinished row.
                    result.append(makeSession(pending: pending, end: nil))
                }
                pending = PendingHistorySession(
                    index: result.count,
                    startedAt: event.date,
                    mode: event.mode ?? "—",
                    address: event.address,
                    preset: event.preset,
                    app: event.app,
                    recording: event.recording ?? false
                )
            case "session_end":
                guard let current = pending else { continue }
                result.append(makeSession(pending: current, end: event))
                pending = nil
            default:
                break
            }
        }
        if let pending {
            result.append(makeSession(pending: pending, end: nil))
        }
        return result
    }

    private static func makeSession(
        pending: PendingHistorySession,
        end: HistoryEvent?
    ) -> HistorySession {
        HistorySession(
            id: "\(pending.index)-\(mirandroHistoryTimestamp(pending.startedAt))",
            startedAt: pending.startedAt,
            mode: pending.mode,
            address: pending.address,
            preset: pending.preset,
            app: pending.app,
            recording: pending.recording,
            endReason: end?.reason,
            durationSec: end?.durationSec,
            avgFps: end?.avgFps,
            avgPingMs: end?.avgPingMs,
            maxPingMs: end?.maxPingMs,
            skippedFrames: end?.skippedFrames,
            reconnectCount: end?.reconnectCount,
            estimatedMB: end?.estimatedMB
        )
    }

    static func filteredEvents(_ events: [HistoryEvent], range: HistoryExportRange, now: Date) -> [HistoryEvent] {
        guard let days = range.cutoffDays else { return events }
        let cutoff = now.addingTimeInterval(-Double(days) * 24 * 3600)
        return events.filter { $0.date >= cutoff }
    }

    static func filteredSessions(_ sessions: [HistorySession], range: HistoryExportRange, now: Date) -> [HistorySession] {
        guard let days = range.cutoffDays else { return sessions }
        let cutoff = now.addingTimeInterval(-Double(days) * 24 * 3600)
        return sessions.filter { $0.startedAt >= cutoff }
    }

    static func sevenDaySummary(events: [HistoryEvent], now: Date = Date()) -> String {
        let sessions = filteredSessions(sessions(from: events), range: .sevenDays, now: now)
        let totalSeconds = sessions.compactMap(\.durationSec).reduce(0, +)
        let hours = totalSeconds / 3600
        let drops = sessions.filter { $0.endReason == "drop" }.count
        let sessionWord = sessions.count == 1 ? "session" : "sessions"
        let dropWord = drops == 1 ? "drop" : "drops"
        return "\(sessions.count) \(sessionWord) · \(number(hours, decimals: 1))h · \(drops) \(dropWord)"
    }

    // MARK: Formatting helpers

    static func number(_ value: Double?, decimals: Int = 1) -> String {
        guard let value, value.isFinite else { return "—" }
        return String(
            format: "%.\(decimals)f",
            locale: Locale(identifier: "en_US_POSIX"),
            value
        )
    }

    static func formatDuration(_ seconds: Double?) -> String {
        guard let seconds, seconds.isFinite else { return "—" }
        let total = max(0, Int(seconds.rounded()))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return "\(hours)h \(String(format: "%02d", minutes))m \(String(format: "%02d", secs))s"
        }
        if minutes > 0 {
            return "\(minutes)m \(String(format: "%02d", secs))s"
        }
        return "\(secs)s"
    }

    static func formatPing(_ milliseconds: Double?) -> String {
        guard milliseconds != nil else { return "—" }
        return "\(number(milliseconds, decimals: 1)) ms"
    }

    static func formatFPS(_ fps: Double?) -> String {
        guard fps != nil else { return "—" }
        return "\(number(fps, decimals: 1)) fps"
    }

    static func formatEstimated(_ mb: Double?) -> String {
        guard mb != nil else { return "—" }
        return "\(number(mb, decimals: 2)) MB (est.)"
    }

    static func reasonLabel(_ reason: String?) -> String {
        switch reason {
        case "user_stop": return "Stopped by user"
        case "drop": return "Connection dropped"
        case "time_limit": return "Time limit reached"
        case "quit": return "App quit"
        default: return reason ?? "—"
        }
    }

    static func dateTime(_ date: Date, locale: Locale = Locale(identifier: "en_US_POSIX")) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: date)
    }

    static func dateTimeWithSeconds(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: date)
    }

    // MARK: Markdown export

    static func markdown(
        events: [HistoryEvent],
        range: HistoryExportRange,
        now: Date = Date(),
        version: String,
        deviceModel: String?
    ) -> String {
        let sessions = filteredSessions(sessions(from: events), range: range, now: now)
        let rangedEvents = filteredEvents(events, range: range, now: now)

        let totalDuration = sessions.compactMap(\.durationSec).reduce(0, +)
        let pings = sessions.compactMap(\.avgPingMs)
        let averagePing = pings.isEmpty ? nil : pings.reduce(0, +) / Double(pings.count)
        let dropCount = sessions.filter { $0.endReason == "drop" }.count
        let reconnectSuccess = rangedEvents.filter { $0.type == "reconnect_success" }.count
        let reconnectFailed = rangedEvents.filter { $0.type == "reconnect_failed" }.count
        let totalEstimated = sessions.compactMap(\.estimatedMB).reduce(0, +)

        let createdFormatter = DateFormatter()
        createdFormatter.locale = Locale(identifier: "en_US_POSIX")
        createdFormatter.calendar = Calendar(identifier: .gregorian)
        createdFormatter.timeZone = TimeZone.current
        createdFormatter.dateFormat = "d MMM yyyy HH:mm"
        let created = createdFormatter.string(from: now)
        let model = (deviceModel?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? "unknown"

        var lines: [String] = []
        lines.append("# Mirandro History")
        lines.append("- Generated: \(created) · Version: \(version) · Device: \(model) · Range: \(range.title)")
        lines.append("")
        lines.append("## Summary")
        lines.append("")
        lines.append("| Metric | Value |")
        lines.append("| --- | --- |")
        lines.append("| Total sessions | \(sessions.count) |")
        lines.append("| Total duration | \(formatDuration(totalDuration)) |")
        lines.append("| Average ping | \(formatPing(averagePing)) |")
        lines.append("| Drops | \(dropCount) |")
        lines.append("| Reconnects succeeded | \(reconnectSuccess) |")
        lines.append("| Reconnects failed | \(reconnectFailed) |")
        lines.append("| Estimated data | \(formatEstimated(totalEstimated)) |")
        lines.append("")
        lines.append("## Sessions")
        lines.append("")
        lines.append("| Date | Mode | Duration | Avg FPS | Avg Ping | Drops | Estimated Data | End Reason |")
        lines.append("| --- | --- | --- | --- | --- | --- | --- | --- |")
        for session in sessions {
            lines.append(
                "| \(dateTime(session.startedAt)) | \(session.mode) | \(formatDuration(session.durationSec)) | \(formatFPS(session.avgFps)) | \(formatPing(session.avgPingMs)) | \(session.drops) | \(formatEstimated(session.estimatedMB)) | \(reasonLabel(session.endReason)) |"
            )
        }
        lines.append("")
        lines.append("## Notable Events")
        lines.append("")
        let important = rangedEvents.filter {
            ["drop_detected", "reconnect_attempt", "reconnect_success", "reconnect_failed", "connect_failed"].contains($0.type)
        }
        if important.isEmpty {
            lines.append("- No notable events in this range.")
        } else {
            for event in important {
                let stamp = dateTimeWithSeconds(event.date)
                switch event.type {
                case "drop_detected":
                    lines.append("- \(stamp) · Connection dropped: \(event.reason ?? "unknown")")
                case "reconnect_attempt":
                    lines.append("- \(stamp) · Reconnect attempt #\(event.n ?? 0)")
                case "reconnect_success":
                    lines.append("- \(stamp) · Reconnected")
                case "reconnect_failed":
                    lines.append("- \(stamp) · Reconnect failed: \(event.reason ?? "unknown")")
                case "connect_failed":
                    lines.append("- \(stamp) · Connection failed: \(event.reason ?? "unknown")")
                default:
                    break
                }
            }
        }
        lines.append("")
        return lines.joined(separator: "\n")
    }
}
