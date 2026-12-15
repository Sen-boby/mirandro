import Darwin
import Foundation

/// Shared helpers for files Mirandro writes under
/// `~/Library/Application Support/Mirandro/`.
enum MirandroSupportFiles {
    static var directoryURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Mirandro", isDirectory: true)
    }

    static func ensureDirectory(_ url: URL) throws {
        try FileManager.default.createDirectory(
            at: url,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
    }

    /// Atomic temp-file + rename write. The file is private (0600) both before
    /// and after the rename, so no partial or world-readable file is exposed.
    static func writePrivateAtomically(_ data: Data, to url: URL) throws {
        let directory = url.deletingLastPathComponent()
        try ensureDirectory(directory)

        let tempURL = directory.appendingPathComponent(
            ".\(url.lastPathComponent).\(UUID().uuidString).tmp"
        )
        let tempPath = tempURL.path
        let fd = open(tempPath, O_WRONLY | O_CREAT | O_EXCL, S_IRUSR | S_IWUSR)
        guard fd >= 0 else {
            throw NSError(
                domain: NSPOSIXErrorDomain,
                code: Int(errno),
                userInfo: [NSFilePathErrorKey: tempPath]
            )
        }

        var writeError: Error?
        var written = 0
        data.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.bindMemory(to: UInt8.self).baseAddress else { return }
            while written < data.count {
                let result = Darwin.write(fd, base + written, data.count - written)
                if result < 0 {
                    if errno == EINTR { continue }
                    writeError = NSError(
                        domain: NSPOSIXErrorDomain,
                        code: Int(errno),
                        userInfo: [NSFilePathErrorKey: tempPath]
                    )
                    return
                }
                written += result
            }
        }
        _ = fchmod(fd, S_IRUSR | S_IWUSR)
        let closeResult = close(fd)
        if writeError == nil, closeResult != 0 {
            writeError = NSError(
                domain: NSPOSIXErrorDomain,
                code: Int(errno),
                userInfo: [NSFilePathErrorKey: tempPath]
            )
        }
        if let writeError {
            unlink(tempPath)
            throw writeError
        }

        if rename(tempPath, url.path) != 0 {
            let error = NSError(
                domain: NSPOSIXErrorDomain,
                code: Int(errno),
                userInfo: [NSFilePathErrorKey: url.path]
            )
            unlink(tempPath)
            throw error
        }
        _ = chmod(url.path, S_IRUSR | S_IWUSR)
    }

    static func ensurePrivateFile(at url: URL) throws {
        try ensureDirectory(url.deletingLastPathComponent())
        if !FileManager.default.fileExists(atPath: url.path) {
            let fd = open(url.path, O_WRONLY | O_CREAT | O_EXCL, S_IRUSR | S_IWUSR)
            if fd >= 0 { _ = close(fd) }
        }
        _ = chmod(url.path, S_IRUSR | S_IWUSR)
    }

    static func iso8601UTC(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter.string(from: date)
    }
}

/// Fixed shape of `status.json`; every key is always emitted, unknown values
/// are JSON null. `statusJSON` is used instead of Codable so nil optionals
/// cannot be dropped by the encoder.
struct MirandroStatusSnapshot: Equatable {
    var connectionMode: String
    var connectionAddress: String?
    var connectionSerial: String?
    var connectionState: String
    var sessionActive: Bool
    var sessionStartedAt: Date?
    var sessionApp: String?
    var sessionRecording: Bool
    var sessionFPS: Int?
    var sessionPingMs: Double?
    var deviceModel: String?
    var batteryPercent: Int?
    var temperatureC: Double?
    var powered: Bool?
    var tailscalePathType: String?

    func jsonObject(updatedAt: Date, appRunning: Bool) -> [String: Any] {
        func nullable(_ value: Any?) -> Any { value ?? NSNull() }
        return [
            "schema": 1,
            "updatedAt": MirandroSupportFiles.iso8601UTC(updatedAt),
            "appRunning": appRunning,
            "connection": [
                "mode": connectionMode,
                "address": nullable(connectionAddress),
                "serial": nullable(connectionSerial),
                "state": connectionState
            ],
            "session": [
                "active": sessionActive,
                "startedAt": nullable(sessionStartedAt.map { MirandroSupportFiles.iso8601UTC($0) }),
                "app": nullable(sessionApp),
                "recording": sessionRecording,
                "fps": nullable(sessionFPS),
                "pingMs": nullable(sessionPingMs)
            ],
            "device": [
                "model": nullable(deviceModel),
                "batteryPercent": nullable(batteryPercent),
                "temperatureC": nullable(temperatureC),
                "powered": nullable(powered)
            ],
            "tailscale": [
                "pathType": nullable(tailscalePathType)
            ]
        ]
    }

    func write(updatedAt: Date = Date(), appRunning: Bool) {
        let url = MirandroSupportFiles.directoryURL.appendingPathComponent("status.json")
        guard JSONSerialization.isValidJSONObject(jsonObject(updatedAt: updatedAt, appRunning: appRunning)),
              let data = try? JSONSerialization.data(
                  withJSONObject: jsonObject(updatedAt: updatedAt, appRunning: appRunning),
                  options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
              ) else {
            return
        }
        var payload = data
        payload.append(0x0A)
        try? MirandroSupportFiles.writePrivateAtomically(payload, to: url)
    }
}
