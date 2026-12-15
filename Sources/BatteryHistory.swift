import Foundation

/// One recorded battery reading, encoded compactly:
/// `{"t":1762…,"l":85,"c":31.2,"p":true}` — epoch seconds, level percent,
/// temperature in °C with one decimal, powered flag.
struct BatterySample: Codable, Sendable, Equatable {
    /// Epoch seconds, rounded to whole seconds.
    let time: Double
    let level: Int
    let temperature: Double
    let powered: Bool

    enum CodingKeys: String, CodingKey {
        case time = "t"
        case level = "l"
        case temperature = "c"
        case powered = "p"
    }

    init(time: Date, level: Int, temperature: Double, powered: Bool) {
        self.time = time.timeIntervalSince1970.rounded()
        self.level = level
        self.temperature = (temperature * 10).rounded() / 10
        self.powered = powered
    }

    var date: Date {
        Date(timeIntervalSince1970: time)
    }
}

/// Append-only battery/temperature history, persisted as compact JSON at
/// `~/Library/Application Support/Mirandro/battery-history.json`.
///
/// One sample per minute at most (the caller feeds it from the existing
/// battery probe), keeps 7 days, writes at most once every few minutes plus
/// an explicit `flush()` on quit. A corrupt file is discarded: history is a
/// nice-to-have, never worth blocking or crashing over.
@MainActor
final class BatteryHistory {
    static let retention: TimeInterval = 7 * 24 * 3600
    /// Samples older than this gap are treated as unreachable by the chart.
    static let gapThreshold: TimeInterval = 3 * 60

    private static let minWriteInterval: TimeInterval = 180

    private(set) var samples: [BatterySample] = []

    private var lastWriteAt = Date.distantPast
    private var hasPendingWrites = false

    private static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base
            .appendingPathComponent("Mirandro", isDirectory: true)
            .appendingPathComponent("battery-history.json")
    }

    init() {
        load()
    }

    func append(_ sample: BatterySample, now: Date = Date()) {
        samples.append(sample)
        prune(now: now)
        hasPendingWrites = true
        if now.timeIntervalSince(lastWriteAt) >= Self.minWriteInterval {
            flush(now: now)
        }
    }

    func clear() {
        samples = []
        hasPendingWrites = true
        flush()
    }

    /// Samples inside the given window, oldest first.
    func samples(since date: Date) -> [BatterySample] {
        let cutoff = date.timeIntervalSince1970
        return samples.filter { $0.time >= cutoff }
    }

    /// Splits the window into runs of consecutive reachable samples; anything
    /// longer than `gapThreshold` between two samples becomes a gap.
    func segments(since date: Date) -> [[BatterySample]] {
        var result: [[BatterySample]] = []
        var current: [BatterySample] = []
        for sample in samples(since: date) {
            if let last = current.last, sample.time - last.time > Self.gapThreshold {
                result.append(current)
                current = []
            }
            current.append(sample)
        }
        if !current.isEmpty {
            result.append(current)
        }
        return result
    }

    /// Synchronous write of a small file; called from the main actor.
    func flush(now: Date = Date()) {
        guard hasPendingWrites else { return }
        hasPendingWrites = false
        lastWriteAt = now

        let url = Self.fileURL
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let encoder = JSONEncoder()
            let data = try encoder.encode(samples)
            try data.write(to: url, options: .atomic)
        } catch {
            // Retry on the next flush; losing one write window is fine.
            hasPendingWrites = true
        }
    }

    private func load() {
        let url = Self.fileURL
        guard let data = try? Data(contentsOf: url) else { return }
        guard let decoded = try? JSONDecoder().decode([BatterySample].self, from: data) else {
            // Corrupt file: start fresh.
            try? FileManager.default.removeItem(at: url)
            return
        }
        samples = decoded
        prune(now: Date())
        hasPendingWrites = false
    }

    private func prune(now: Date) {
        let cutoff = now.timeIntervalSince1970 - Self.retention
        // Samples are chronological (oldest first): drop everything before
        // the first sample that is still inside the retention window.
        guard let index = samples.firstIndex(where: { $0.time >= cutoff }) else {
            samples = []
            return
        }
        guard index > 0 else { return }
        samples.removeSubrange(0..<index)
    }
}
