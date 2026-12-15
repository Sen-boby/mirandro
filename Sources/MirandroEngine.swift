import Darwin
import Foundation

// MARK: - Public model

enum ConnectionMode: String, CaseIterable, Identifiable, Sendable {
    case wifiIP = "Wi-Fi"
    case tailscale = "Tailscale"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .wifiIP: return "USB / Wi-Fi"
        case .tailscale: return "Tailscale"
        }
    }
}

enum AdbDeviceState: String, Sendable {
    case device
    case offline
    case unauthorized

    var label: String {
        switch self {
        case .device: return "ready"
        case .offline: return "offline"
        case .unauthorized: return "unauthorized"
        }
    }
}

struct AdbDevice: Identifiable, Equatable, Sendable {
    let serial: String
    let state: AdbDeviceState
    let isUSB: Bool
    let model: String?

    var id: String { serial }
}

enum LaunchFailureReason: String, Sendable {
    case adbNotFound
    case scrcpyNotFound
    case invalidAddress
    case unauthorized
    case localNetworkDenied
    case connectionFailed
    case scrcpyLaunchFailed
    case recordingSetupFailed
    case sessionNotRunning
    case sessionStopFailed
}

enum TCPProbeResult: Sendable, Equatable {
    case reachable(latencyMs: Double)
    case connectionRefused
    case localNetworkDenied(errnoCode: Int32)
    case noRouteToHost(errnoCode: Int32)
    case timedOut
    case invalidAddress
    case otherError(errnoCode: Int32, detail: String)

    var isLocalNetworkPermissionSignal: Bool {
        switch self {
        case .localNetworkDenied, .noRouteToHost:
            return true
        default:
            return false
        }
    }
}

struct LaunchResult: Sendable {
    let succeeded: Bool
    let message: String
    let normalizedAddress: String?
    let connectedSerial: String?
    let connectedViaUSB: Bool
    let connectedMode: ConnectionMode?
    let failureReason: LaunchFailureReason?
    let logPath: String?
    /// PIDs of the freshly started `script` wrapper and its scrcpy child, so
    /// the store can watch liveness locally without spawning `ps`.
    let scrcpyPID: Int32?
    let scriptPID: Int32?
    /// Exact recording file started by this launch, when recording was on.
    let recordPath: String?

    static func success(
        message: String,
        normalizedAddress: String?,
        serial: String,
        viaUSB: Bool,
        connectedMode: ConnectionMode? = nil,
        logPath: String,
        scrcpyPID: Int32,
        scriptPID: Int32,
        recordPath: String? = nil
    ) -> LaunchResult {
        LaunchResult(
            succeeded: true,
            message: message,
            normalizedAddress: normalizedAddress,
            connectedSerial: serial,
            connectedViaUSB: viaUSB,
            connectedMode: connectedMode,
            failureReason: nil,
            logPath: logPath,
            scrcpyPID: scrcpyPID,
            scriptPID: scriptPID,
            recordPath: recordPath
        )
    }

    static func failure(
        _ message: String,
        reason: LaunchFailureReason,
        normalizedAddress: String? = nil,
        logPath: String? = nil
    ) -> LaunchResult {
        LaunchResult(
            succeeded: false,
            message: message,
            normalizedAddress: normalizedAddress,
            connectedSerial: nil,
            connectedViaUSB: false,
            connectedMode: nil,
            failureReason: reason,
            logPath: logPath,
            scrcpyPID: nil,
            scriptPID: nil,
            recordPath: nil
        )
    }
}

struct TcpipResult: Sendable, Equatable {
    let succeeded: Bool
    let message: String
    let wifiIPv4: String?

    static func success(message: String, wifiIPv4: String? = nil) -> TcpipResult {
        TcpipResult(succeeded: true, message: message, wifiIPv4: wifiIPv4)
    }

    static func failure(_ message: String, wifiIPv4: String? = nil) -> TcpipResult {
        TcpipResult(succeeded: false, message: message, wifiIPv4: wifiIPv4)
    }
}

struct ScreenshotResult: Sendable {
    let succeeded: Bool
    let message: String
    let fileURL: URL?
    let pngData: Data?

    static func success(message: String, fileURL: URL, pngData: Data) -> ScreenshotResult {
        ScreenshotResult(
            succeeded: true,
            message: message,
            fileURL: fileURL,
            pngData: pngData
        )
    }

    static func failure(_ message: String) -> ScreenshotResult {
        ScreenshotResult(
            succeeded: false,
            message: message,
            fileURL: nil,
            pngData: nil
        )
    }
}

struct TransferFailure: Sendable, Equatable {
    let fileName: String
    let reason: String
}

struct TransferResult: Sendable {
    let succeeded: Bool
    let message: String
    let pushedCount: Int
    let installedCount: Int
    let failures: [TransferFailure]
}

enum DeviceKeyAction: String, CaseIterable, Identifiable, Sendable {
    case back
    case home
    case recents
    case volumeDown
    case volumeUp
    case power

    var id: String { rawValue }

    var keyCode: Int {
        switch self {
        case .back: return 4
        case .home: return 3
        case .recents: return 187
        case .volumeDown: return 25
        case .volumeUp: return 24
        case .power: return 26
        }
    }

    var displayName: String {
        switch self {
        case .back: return "Back"
        case .home: return "Home"
        case .recents: return "Recents"
        case .volumeDown: return "Volume down"
        case .volumeUp: return "Volume up"
        case .power: return "Power (wake/sleep)"
        }
    }
}

struct ActionResult: Sendable {
    let succeeded: Bool
    let message: String

    static func success(_ message: String) -> ActionResult {
        ActionResult(succeeded: true, message: message)
    }

    static func failure(_ message: String) -> ActionResult {
        ActionResult(succeeded: false, message: message)
    }
}

enum PhoneLockState: Sendable {
    case locked
    case unlocked
    case unknown
}

enum PhoneLockProbeResult: Sendable {
    case locked(serial: String)
    case unlocked
    case unknown
    case noDevice
    case failure(String)
}

enum DeviceSerialResolution: Sendable {
    case success(String)
    case failure(String)
}

enum AddressValidationError: LocalizedError, Sendable {
    case invalidAddress(String)

    var errorDescription: String? {
        switch self {
        case .invalidAddress(let value):
            return "Invalid IP address format: \"\(value)\". Use an IPv4 address with an optional port, e.g., 192.168.x.x or 192.168.x.x:5555."
        }
    }
}

// MARK: - Session configuration

/// Complete set of options forwarded to scrcpy 5.0.1.
///
/// The struct is intentionally value-typed and `Codable` so the UI can persist
/// it (for example with `@AppStorage`) and pass it to `restartSession(config:)`
/// without restarting Mirandro.
struct SessionConfig: Codable, Sendable, Equatable {
    enum QualityPreset: String, Codable, Sendable, CaseIterable, Identifiable {
        case saver
        case balanced
        case sharp
        case custom

        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .saver: return "Saver"
            case .balanced: return "Balanced"
            case .sharp: return "Sharp"
            case .custom: return "Custom"
            }
        }

        var maxSize: Int? {
            switch self {
            case .saver: return 960
            case .balanced: return 1080
            case .sharp: return 1600
            case .custom: return nil
            }
        }

        var videoBitRate: String {
            switch self {
            case .saver: return "2M"
            case .balanced: return "3M"
            case .sharp: return "6M"
            case .custom: return "8M"
            }
        }

        var maxFPS: Int? {
            switch self {
            case .saver, .custom: return 30
            case .balanced, .sharp: return 60
            }
        }
    }

    enum RecordFormat: String, Codable, Sendable, CaseIterable, Identifiable {
        case mkv
        case mp4

        var id: String { rawValue }
    }

    enum CameraFacing: String, Codable, Sendable, CaseIterable, Identifiable {
        case back
        case front

        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .back: return "Back"
            case .front: return "Front"
            }
        }
    }

    enum VideoCodec: String, Codable, Sendable, CaseIterable, Identifiable {
        case h264
        case h265

        var id: String { rawValue }
    }

    enum AudioSource: String, Codable, Sendable, CaseIterable, Identifiable {
        case output
        case mic

        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .output: return "Phone audio (output)"
            case .mic: return "Phone mic (mic)"
            }
        }
    }

    var preset: QualityPreset {
        didSet {
            guard preset != .custom else { return }
            applyQualityPreset()
        }
    }

    /// `nil` means native resolution (no `--max-size` flag).
    var maxSize: Int?
    /// Bit rate as accepted by scrcpy, for example `"8M"` or `"8000000"`.
    var videoBitRate: String
    var maxFPS: Int?
    /// H.265 is only emitted as `--video-codec=h265`; H.264 is scrcpy's
    /// default and stays implicit.
    var videoCodec: VideoCodec
    /// Video buffering delay in milliseconds; `0` keeps the lowest latency
    /// and emits no `--video-buffer` flag.
    var videoBufferMs: Int
    var turnScreenOff: Bool
    var stayAwake: Bool
    var audioEnabled: Bool
    var clipboardAutosyncEnabled: Bool

    var recordEnabled: Bool
    var recordPath: String?
    var recordFormat: RecordFormat
    var recordOrientation: RecordOrientation
    var noAudioPlayback: Bool
    var disableMouseHover: Bool

    // Opsi scrcpy lainnya (Lanjutan > "Opsi scrcpy lainnya").
    /// `--no-control`: mirror in read-only mode.
    var noControlMode: Bool
    /// `--always-on-top` (Mac window above other windows).
    var alwaysOnTop: Bool
    /// `--fullscreen` (start in fullscreen).
    var startFullscreen: Bool
    /// `--disable-screensaver` while mirroring.
    var disableScreensaver: Bool
    /// Session time limit in minutes; `0` emits no `--time-limit` flag.
    var timeLimitMinutes: Int
    /// `--audio-source`; only emitted while `audioEnabled` is true.
    var audioSource: AudioSource
    /// `--display-id`; `0` is the main display and scrcpy's default, so no
    /// flag is emitted for it.
    var displayId: Int

    var virtualDisplayEnabled: Bool
    var virtualDisplayWidth: Int?
    var virtualDisplayHeight: Int?
    var virtualDisplayDPI: Int?
    /// Initial (virtual) display orientation; `.auto` emits no flag.
    var displayOrientation: DisplayOrientation

    var hidInputEnabled: Bool
    var cameraModeEnabled: Bool
    var cameraFacing: CameraFacing
    var cameraId: String
    var cameraSize: String
    var cameraFps: Int
    var cameraTorch: Bool
    var preferredSerialOverride: String?
    var startAppPackage: String?
    var startAppName: String?
    var printFPS: Bool

    init(
        preset: QualityPreset = .balanced,
        maxSize: Int? = nil,
        videoBitRate: String = "8M",
        maxFPS: Int? = nil,
        videoCodec: VideoCodec = .h264,
        videoBufferMs: Int = 0,
        turnScreenOff: Bool = true,
        stayAwake: Bool = true,
        audioEnabled: Bool = true,
        clipboardAutosyncEnabled: Bool = true,
        recordEnabled: Bool = false,
        recordPath: String? = nil,
        recordFormat: RecordFormat = .mkv,
        recordOrientation: RecordOrientation = .auto,
        noAudioPlayback: Bool = false,
        disableMouseHover: Bool = false,
        noControlMode: Bool = false,
        alwaysOnTop: Bool = false,
        startFullscreen: Bool = false,
        disableScreensaver: Bool = false,
        timeLimitMinutes: Int = 0,
        audioSource: AudioSource = .output,
        displayId: Int = 0,
        virtualDisplayEnabled: Bool = false,
        virtualDisplayWidth: Int? = nil,
        virtualDisplayHeight: Int? = nil,
        virtualDisplayDPI: Int? = nil,
        displayOrientation: DisplayOrientation = .auto,
        hidInputEnabled: Bool = false,
        cameraModeEnabled: Bool = false,
        cameraFacing: CameraFacing = .back,
        cameraId: String = "",
        cameraSize: String = "",
        cameraFps: Int = 0,
        cameraTorch: Bool = false,
        preferredSerialOverride: String? = nil,
        startAppPackage: String? = nil,
        startAppName: String? = nil,
        printFPS: Bool = true
    ) {
        self.preset = preset
        self.maxSize = maxSize
        self.videoBitRate = videoBitRate
        self.maxFPS = maxFPS
        self.videoCodec = videoCodec
        self.videoBufferMs = videoBufferMs
        self.turnScreenOff = turnScreenOff
        self.stayAwake = stayAwake
        self.audioEnabled = audioEnabled
        self.clipboardAutosyncEnabled = clipboardAutosyncEnabled
        self.recordEnabled = recordEnabled
        self.recordPath = recordPath
        self.recordFormat = recordFormat
        self.recordOrientation = recordOrientation
        self.noAudioPlayback = noAudioPlayback
        self.disableMouseHover = disableMouseHover
        self.noControlMode = noControlMode
        self.alwaysOnTop = alwaysOnTop
        self.startFullscreen = startFullscreen
        self.disableScreensaver = disableScreensaver
        self.timeLimitMinutes = timeLimitMinutes
        self.audioSource = audioSource
        self.displayId = displayId
        self.virtualDisplayEnabled = virtualDisplayEnabled
        self.virtualDisplayWidth = virtualDisplayWidth
        self.virtualDisplayHeight = virtualDisplayHeight
        self.virtualDisplayDPI = virtualDisplayDPI
        self.displayOrientation = displayOrientation
        self.hidInputEnabled = hidInputEnabled
        self.cameraModeEnabled = cameraModeEnabled
        self.cameraFacing = cameraFacing
        self.cameraId = cameraId
        self.cameraSize = cameraSize
        self.cameraFps = cameraFps
        self.cameraTorch = cameraTorch
        self.preferredSerialOverride = preferredSerialOverride
        self.startAppPackage = startAppPackage
        self.startAppName = startAppName
        self.printFPS = printFPS

        if preset != .custom {
            applyQualityPreset()
        }
    }

    init(turnScreenOff: Bool, stayAwake: Bool) {
        self.init(
            preset: .balanced,
            turnScreenOff: turnScreenOff,
            stayAwake: stayAwake
        )
    }

    mutating func applyQualityPreset() {
        switch preset {
        case .saver:
            maxSize = 960
            videoBitRate = "2M"
            maxFPS = 30
        case .balanced:
            maxSize = 1080
            videoBitRate = "3M"
            maxFPS = 60
        case .sharp:
            maxSize = 1600
            videoBitRate = "6M"
            maxFPS = 60
        case .custom:
            break
        }
    }

    /// Renders the value for `--new-display=<WxH/DPI>`.
    var newDisplayArgument: String? {
        guard virtualDisplayEnabled else { return nil }
        guard let width = virtualDisplayWidth,
              let height = virtualDisplayHeight,
              width > 0,
              height > 0 else {
            return nil
        }

        var value = "\(width)x\(height)"
        if let dpi = virtualDisplayDPI, dpi > 0 {
            value += "/\(dpi)"
        }
        return value
    }

    /// Default target: `~/Movies/Mirandro/mirandro-yyyyMMdd-HHmmss.<format>`.
    func resolvedRecordURL(now: Date = Date()) -> URL {
        let fileManager = FileManager.default

        if let rawPath = recordPath?.trimmingCharacters(in: .whitespacesAndNewlines),
           !rawPath.isEmpty {
            let expanded = (rawPath as NSString).expandingTildeInPath
            var url = URL(fileURLWithPath: expanded)
            if url.pathExtension.isEmpty {
                url.appendPathExtension(recordFormat.rawValue)
            }
            return url
        }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyyMMdd-HHmmss"

        let filename = "mirandro-\(formatter.string(from: now)).\(recordFormat.rawValue)"
        let directory = fileManager.homeDirectoryForCurrentUser
            .appendingPathComponent("Movies", isDirectory: true)
            .appendingPathComponent("Mirandro", isDirectory: true)
        return directory.appendingPathComponent(filename)
    }

    private enum CodingKeys: String, CodingKey {
        case preset
        case maxSize
        case videoBitRate
        case maxFPS
        case videoCodec
        case videoBufferMs
        case turnScreenOff
        case stayAwake
        case audioEnabled
        case clipboardAutosyncEnabled
        case recordEnabled
        case recordPath
        case recordFormat
        case recordOrientation
        case noAudioPlayback
        case disableMouseHover
        case noControlMode
        case alwaysOnTop
        case startFullscreen
        case disableScreensaver
        case timeLimitMinutes
        case audioSource
        case displayId
        case virtualDisplayEnabled
        case virtualDisplayWidth
        case virtualDisplayHeight
        case virtualDisplayDPI
        case displayOrientation
        case hidInputEnabled
        case cameraModeEnabled
        case cameraFacing
        case cameraId
        case cameraSize
        case cameraFps
        case cameraTorch
        case preferredSerialOverride
        case startAppPackage
        case startAppName
        case printFPS
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        preset = try container.decodeIfPresent(QualityPreset.self, forKey: .preset) ?? .balanced
        maxSize = try container.decodeIfPresent(Int.self, forKey: .maxSize)
        videoBitRate = try container.decodeIfPresent(String.self, forKey: .videoBitRate) ?? "8M"
        maxFPS = try container.decodeIfPresent(Int.self, forKey: .maxFPS)
        videoCodec = try container.decodeIfPresent(VideoCodec.self, forKey: .videoCodec) ?? .h264
        videoBufferMs = try container.decodeIfPresent(Int.self, forKey: .videoBufferMs) ?? 0
        turnScreenOff = try container.decodeIfPresent(Bool.self, forKey: .turnScreenOff) ?? true
        stayAwake = try container.decodeIfPresent(Bool.self, forKey: .stayAwake) ?? true
        audioEnabled = try container.decodeIfPresent(Bool.self, forKey: .audioEnabled) ?? true
        clipboardAutosyncEnabled = try container.decodeIfPresent(Bool.self, forKey: .clipboardAutosyncEnabled) ?? true
        recordEnabled = try container.decodeIfPresent(Bool.self, forKey: .recordEnabled) ?? false
        recordPath = try container.decodeIfPresent(String.self, forKey: .recordPath)
        recordFormat = try container.decodeIfPresent(RecordFormat.self, forKey: .recordFormat) ?? .mkv
        recordOrientation = try container.decodeIfPresent(RecordOrientation.self, forKey: .recordOrientation) ?? .auto
        noAudioPlayback = try container.decodeIfPresent(Bool.self, forKey: .noAudioPlayback) ?? false
        disableMouseHover = try container.decodeIfPresent(Bool.self, forKey: .disableMouseHover) ?? false
        noControlMode = try container.decodeIfPresent(Bool.self, forKey: .noControlMode) ?? false
        alwaysOnTop = try container.decodeIfPresent(Bool.self, forKey: .alwaysOnTop) ?? false
        startFullscreen = try container.decodeIfPresent(Bool.self, forKey: .startFullscreen) ?? false
        disableScreensaver = try container.decodeIfPresent(Bool.self, forKey: .disableScreensaver) ?? false
        timeLimitMinutes = try container.decodeIfPresent(Int.self, forKey: .timeLimitMinutes) ?? 0
        audioSource = try container.decodeIfPresent(AudioSource.self, forKey: .audioSource) ?? .output
        displayId = try container.decodeIfPresent(Int.self, forKey: .displayId) ?? 0
        virtualDisplayEnabled = try container.decodeIfPresent(Bool.self, forKey: .virtualDisplayEnabled) ?? false
        virtualDisplayWidth = try container.decodeIfPresent(Int.self, forKey: .virtualDisplayWidth)
        virtualDisplayHeight = try container.decodeIfPresent(Int.self, forKey: .virtualDisplayHeight)
        virtualDisplayDPI = try container.decodeIfPresent(Int.self, forKey: .virtualDisplayDPI)
        displayOrientation = try container.decodeIfPresent(DisplayOrientation.self, forKey: .displayOrientation) ?? .auto
        hidInputEnabled = try container.decodeIfPresent(Bool.self, forKey: .hidInputEnabled) ?? false
        cameraModeEnabled = try container.decodeIfPresent(Bool.self, forKey: .cameraModeEnabled) ?? false
        cameraFacing = try container.decodeIfPresent(CameraFacing.self, forKey: .cameraFacing) ?? .back
        cameraId = try container.decodeIfPresent(String.self, forKey: .cameraId) ?? ""
        cameraSize = try container.decodeIfPresent(String.self, forKey: .cameraSize) ?? ""
        cameraFps = try container.decodeIfPresent(Int.self, forKey: .cameraFps) ?? 0
        cameraTorch = try container.decodeIfPresent(Bool.self, forKey: .cameraTorch) ?? false
        preferredSerialOverride = try container.decodeIfPresent(String.self, forKey: .preferredSerialOverride)
        startAppPackage = try container.decodeIfPresent(String.self, forKey: .startAppPackage)
        startAppName = try container.decodeIfPresent(String.self, forKey: .startAppName)
        printFPS = try container.decodeIfPresent(Bool.self, forKey: .printFPS) ?? true

        // Presets always win over stale stored values. Only `.custom` keeps
        // exactly what was persisted.
        if preset != .custom {
            applyQualityPreset()
        }
    }
}

// MARK: - Persisted session metadata

/// Metadata stored in `/tmp/mirandro.pid` so a relaunched Mirandro can find the
/// scrcpy process that survived `Cmd+Q`.
struct SessionMetadata: Codable, Sendable, Equatable {
    var scrcpyPID: Int32
    var scriptPID: Int32
    var mode: String
    var serial: String
    var address: String?
    var viaUSB: Bool
    var isRecording: Bool
    var recordPath: String?
    var launchedAppName: String?
    var launchedAt: Date
}

// MARK: - Telemetry

struct BatteryInfo: Sendable, Equatable {
    let level: Int
    let temperatureCelsius: Double
    let isCharging: Bool
    /// True when any powered flag (AC/USB/wireless) is set. Samsung battery
    /// protection keeps reporting "not charging" at its own limit, so this is
    /// the only reliable "charger is plugged in" signal.
    let isPowered: Bool
}

struct ScrcpyTelemetry: Sendable, Equatable {
    var fps: Int?
    var skippedFrames: Int
    var resolution: String?
    var fpsCounterStopped: Bool
    var lastUpdate: Date

    init(
        fps: Int? = nil,
        skippedFrames: Int = 0,
        resolution: String? = nil,
        fpsCounterStopped: Bool = false,
        lastUpdate: Date = .distantPast
    ) {
        self.fps = fps
        self.skippedFrames = skippedFrames
        self.resolution = resolution
        self.fpsCounterStopped = fpsCounterStopped
        self.lastUpdate = lastUpdate
    }
}

enum ConnectionHealth: String, Sendable, CaseIterable {
    case steady = "Static screen"
    case dropping = "Dropping"
    case slowOrDisconnected = "Slow or disconnected"
}

enum ScrcpyTelemetryParser {
    private static let fpsPattern = #"INFO:\s*(\d+)\s*fps(?:\s*\(\+(\d+)\s*frames?\s*skipped\))?"#
    private static let resolutionPattern = #"Texture\s*\([^)]*\):\s*(\d+x\d+)"#

    /// Removes carriage returns, CSI/OSC escape sequences and other C0 control
    /// characters emitted by `script` or by a pty.
    static func clean(_ text: String) -> String {
        var output = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        output = output.replacingOccurrences(
            of: "\u{001B}\\[[0-9;?]*[ -/]*[@-~]",
            with: "",
            options: .regularExpression
        )
        output = output.replacingOccurrences(
            of: "\u{001B}\\][^\u{0007}\u{001B}]*(?:\u{0007}|\u{001B}\\\\)",
            with: "",
            options: .regularExpression
        )

        var filtered = ""
        filtered.reserveCapacity(output.utf8.count)
        for scalar in output.unicodeScalars {
            if scalar == "\n" || scalar == "\t" {
                filtered.unicodeScalars.append(scalar)
            } else if scalar.value >= 0x20 && scalar.value != 0x7F {
                filtered.unicodeScalars.append(scalar)
            }
        }
        return filtered
    }

    /// Applies one complete chunk of log text to an existing telemetry value.
    static func apply(_ text: String, to telemetry: ScrcpyTelemetry) -> ScrcpyTelemetry {
        let cleaned = clean(text)
        var result = telemetry

        guard let fpsRegex = try? NSRegularExpression(pattern: fpsPattern),
              let resolutionRegex = try? NSRegularExpression(pattern: resolutionPattern) else {
            return result
        }

        var sawContent = false
        for rawLine in cleaned.split(whereSeparator: \.isNewline) {
            let line = String(rawLine)
            guard !line.isEmpty else { continue }
            sawContent = true

            if line.contains("FPS counter started") {
                result.fpsCounterStopped = false
            } else if line.contains("FPS counter stopped") {
                result.fpsCounterStopped = true
            } else if line.contains("Device disconnected") {
                result.fpsCounterStopped = true
            }

            if let match = lastMatch(fpsRegex, in: line) {
                if let fpsText = capture(match, at: 1, in: line), let fps = Int(fpsText) {
                    result.fps = fps
                }
                if let skippedText = capture(match, at: 2, in: line), let skipped = Int(skippedText) {
                    result.skippedFrames = skipped
                } else {
                    result.skippedFrames = 0
                }
                result.fpsCounterStopped = false
            }

            if let match = lastMatch(resolutionRegex, in: line),
               let resolution = capture(match, at: 1, in: line) {
                result.resolution = resolution
            }
        }

        if sawContent {
            result.lastUpdate = Date()
        }
        return result
    }

    private static func lastMatch(
        _ regex: NSRegularExpression,
        in text: String
    ) -> NSTextCheckingResult? {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.matches(in: text, range: range).last
    }

    private static func capture(
        _ match: NSTextCheckingResult,
        at index: Int,
        in text: String
    ) -> String? {
        let range = match.range(at: index)
        guard range.location != NSNotFound, let swiftRange = Range(range, in: text) else {
            return nil
        }
        return String(text[swiftRange])
    }
}

/// Incrementally tails `/tmp/mirandro.log` by byte offset, so polling never
/// re-parses the whole file and never blocks the UI.
final class ScrcpyTelemetryMonitor: @unchecked Sendable {
    private let logPath: String
    private let lock = NSLock()
    private var offset: UInt64 = 0
    private var pending = ""
    private var telemetry = ScrcpyTelemetry()

    init(logPath: String = MirandroEngine.logPath) {
        self.logPath = logPath
    }

    func reset() {
        lock.lock()
        offset = 0
        pending = ""
        telemetry = ScrcpyTelemetry()
        lock.unlock()
    }

    func snapshot() -> ScrcpyTelemetry {
        lock.lock()
        defer { lock.unlock() }
        return telemetry
    }

    @discardableResult
    func poll() -> ScrcpyTelemetry {
        lock.lock()
        defer { lock.unlock() }

        let fileManager = FileManager.default
        guard let attributes = try? fileManager.attributesOfItem(atPath: logPath),
              let sizeNumber = attributes[.size] as? NSNumber else {
            return telemetry
        }

        let fileSize = sizeNumber.uint64Value
        if fileSize < offset {
            // The log was truncated or rotated; start over.
            offset = 0
            pending = ""
            telemetry = ScrcpyTelemetry()
        }

        guard fileSize > offset else {
            return telemetry
        }

        guard let handle = try? FileHandle(forReadingFrom: URL(fileURLWithPath: logPath)) else {
            return telemetry
        }
        defer { try? handle.close() }

        do {
            try handle.seek(toOffset: offset)
            let data = try handle.readToEnd() ?? Data()
            guard !data.isEmpty else { return telemetry }

            offset += UInt64(data.count)

            // Normalize CRLF/CR to LF *before* buffering. Swift's Character
            // view treats "\r\n" as one grapheme, so splitting on a plain "\n"
            // would otherwise never find a line boundary for a pty log.
            let chunk = ScrcpyTelemetryParser.clean(String(decoding: data, as: UTF8.self))
            pending += chunk

            if let lastNewline = pending.lastIndex(of: "\n") {
                let complete = String(pending[...lastNewline])
                pending = String(pending[pending.index(after: lastNewline)...])
                telemetry = ScrcpyTelemetryParser.apply(complete, to: telemetry)
            } else if pending.count > 65_536 {
                // Defensive cap if a process never emits a newline.
                pending = String(pending.suffix(32_768))
            }
        } catch {
            // Transient read failure (for example while `script` is still
            // creating the file). The next poll retries from the same offset.
        }

        return telemetry
    }
}

// MARK: - Engine

enum MirandroEngine {
    static let logPath = "/tmp/mirandro.log"
    static let pidPath = "/tmp/mirandro.pid"
    static let scriptBinaryPath = "/usr/bin/script"
    static let preferredBinaryDirectories = ["/opt/homebrew/bin", "/usr/local/bin"]
    static let noDeviceMessage = "No phone connected. Start mirroring or connect a USB cable first."
    static let defaultTailscaleAddress = ""
    static let defaultWifiAddress = ""

    /// Returns any required CLI dependencies (`adb`, `scrcpy`) missing from
    /// `/opt/homebrew/bin`, `/usr/local/bin`, and `PATH`.
    static func missingDependencies() -> [String] {
        var missing: [String] = []
        if resolveBinary("adb") == nil { missing.append("adb") }
        if resolveBinary("scrcpy") == nil { missing.append("scrcpy") }
        return missing
    }

    // MARK: Binary resolution

    /// Resolves a CLI tool without invoking zsh, which is important for GUI apps
    /// whose PATH is usually much smaller than the one in a login shell.
    static func resolveBinary(_ name: String) -> String? {
        for directory in preferredBinaryDirectories {
            let candidate = "\(directory)/\(name)"
            if FileManager.default.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }

        let searchPath = ProcessInfo.processInfo.environment["PATH"] ?? ""
        for directory in searchPath.split(separator: ":") {
            let candidate = "\(directory)/\(name)"
            if FileManager.default.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }

        return nil
    }

    // MARK: - Tailscale CLI

    static let tailscaleCLIPaths = [
        "/Applications/Tailscale.app/Contents/MacOS/Tailscale",
        "/opt/homebrew/bin/tailscale",
        "/usr/local/bin/tailscale"
    ]

    /// First existing candidate wins; nil means the feature stays hidden.
    static func findTailscaleCLI() -> String? {
        tailscaleCLIPaths.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// `tailscale status --json` with a bounded wait. Returns nil on any
    /// failure — callers treat that as "unknown", never as an error.
    static func tailscaleStatusJSON(executable: String) async -> Data? {
        let outcome = await runCapturingBinaryOutput(
            executable: executable,
            arguments: ["status", "--json"],
            environment: ProcessInfo.processInfo.environment,
            timeout: 2
        )
        guard outcome.exitCode == 0, !outcome.stdout.isEmpty else { return nil }
        return outcome.stdout
    }

    static func processEnvironment(adbPath: String) -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        let existingPath = environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:\(existingPath)"
        environment["ADB"] = adbPath
        return environment
    }

    // MARK: Address normalization

    static func normalizeAddress(_ raw: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw AddressValidationError.invalidAddress(raw)
        }

        let hostPart: String
        let portPart: String

        if trimmed.contains(":") {
            let pieces = trimmed.split(separator: ":", omittingEmptySubsequences: false)
            guard pieces.count == 2 else {
                throw AddressValidationError.invalidAddress(raw)
            }
            hostPart = String(pieces[0]).trimmingCharacters(in: .whitespaces)
            portPart = String(pieces[1]).trimmingCharacters(in: .whitespaces)
        } else {
            hostPart = trimmed
            portPart = "5555"
        }

        let octets = hostPart.split(separator: ".", omittingEmptySubsequences: false)
        guard octets.count == 4 else {
            throw AddressValidationError.invalidAddress(raw)
        }

        var canonicalOctets: [String] = []
        canonicalOctets.reserveCapacity(4)
        for octet in octets {
            let text = String(octet)
            guard !text.isEmpty,
                  text.allSatisfy(isASCIIDigit),
                  let value = Int(text),
                  (0...255).contains(value) else {
                throw AddressValidationError.invalidAddress(raw)
            }
            canonicalOctets.append(String(value))
        }

        guard !portPart.isEmpty,
              portPart.allSatisfy(isASCIIDigit),
              let port = Int(portPart),
              (1...65535).contains(port) else {
            throw AddressValidationError.invalidAddress(raw)
        }

        return "\(canonicalOctets.joined(separator: ".")):\(port)"
    }

    private static func isASCIIDigit(_ character: Character) -> Bool {
        character.isASCII && character.isNumber
    }

    // MARK: adb devices parsing

    /// Parses the output of `adb devices -l`.
    ///
    /// When `target` is supplied, stale `offline` entries that belong to a
    /// different network address are ignored. USB devices are serials without
    /// a port and without an mDNS service suffix.
    static func parseDevices(_ output: String, target: String? = nil) -> [AdbDevice] {
        var devices: [AdbDevice] = []

        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            guard !line.hasPrefix("List of devices attached") else { continue }
            guard !line.hasPrefix("* daemon") else { continue }

            let fields = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard fields.count >= 2 else { continue }

            let serial = fields[0]
            guard let state = AdbDeviceState(rawValue: fields[1]) else { continue }

            let isNetworkEntry = serial.contains(":") || serial.contains("_adb")
            if state == .offline, let target, serial != target, isNetworkEntry {
                // An old offline address must not hide a working target or make
                // the UI believe another address is still relevant.
                continue
            }

            var model: String?
            for field in fields.dropFirst(2) where field.hasPrefix("model:") {
                model = String(field.dropFirst("model:".count))
                    .replacingOccurrences(of: "_", with: " ")
            }

            let isUSB = !serial.contains(":")
                && !serial.contains("_adb-tls-connect")
                && !serial.contains("_adb._tcp")

            devices.append(AdbDevice(serial: serial, state: state, isUSB: isUSB, model: model))
        }

        return devices
    }

    // MARK: scrcpy arguments

    /// Backwards-compatible entry point for the original two-toggle UI.
    static func scrcpyArguments(serial: String, turnScreenOff: Bool, stayAwake: Bool) -> [String] {
        scrcpyArguments(
            serial: serial,
            config: SessionConfig(turnScreenOff: turnScreenOff, stayAwake: stayAwake)
        )
    }

    static func scrcpyArguments(serial: String, config: SessionConfig) -> [String] {
        let recordURL = config.recordEnabled ? config.resolvedRecordURL() : nil
        return scrcpyArguments(serial: serial, config: config, recordURL: recordURL)
    }

    private static func scrcpyArguments(
        serial: String,
        config: SessionConfig,
        recordURL: URL?
    ) -> [String] {
        buildScrcpyArguments(serial: serial, config: config, recordPath: recordURL)
    }

    static func diagnosticCommand(serial: String, config: SessionConfig) -> String {
        let metadata = SessionMetadataStore.shared.load()
        let recordURL: URL?
        if config.recordEnabled {
            if let path = metadata?.recordPath, metadata?.serial == serial {
                recordURL = URL(fileURLWithPath: path)
            } else {
                recordURL = config.resolvedRecordURL()
            }
        } else {
            recordURL = nil
        }

        let executable = resolveBinary("scrcpy") ?? "/opt/homebrew/bin/scrcpy"
        let arguments = buildScrcpyArguments(serial: serial, config: config, recordPath: recordURL)
        return ScrcpyCommandFormatter.command(executable: executable, arguments: arguments)
    }

    static func logFileURL(creatingIfNeeded: Bool = false) -> URL {
        let url = URL(fileURLWithPath: logPath)
        if creatingIfNeeded, !FileManager.default.fileExists(atPath: logPath) {
            FileManager.default.createFile(atPath: logPath, contents: nil)
        }
        return url
    }

    // MARK: Launch

    static func launch(
        mode: ConnectionMode,
        tailscaleAddress: String,
        wifiAddress: String,
        turnScreenOff: Bool,
        stayAwake: Bool
    ) async -> LaunchResult {
        await launch(
            mode: mode,
            tailscaleAddress: tailscaleAddress,
            wifiAddress: wifiAddress,
            config: SessionConfig(turnScreenOff: turnScreenOff, stayAwake: stayAwake)
        )
    }

    static func launch(
        mode: ConnectionMode,
        tailscaleAddress: String,
        wifiAddress: String,
        config: SessionConfig,
        autoFallbackToTailscale: Bool = false
    ) async -> LaunchResult {
        guard let adbPath = resolveBinary("adb") else {
            return .failure(
                "`adb` was not found. Install it via `brew install scrcpy` (or `brew install android-platform-tools`) and ensure it is in /opt/homebrew/bin or /usr/local/bin.",
                reason: .adbNotFound
            )
        }

        guard let scrcpyPath = resolveBinary("scrcpy") else {
            return .failure(
                "`scrcpy` was not found. Install it via `brew install scrcpy` and ensure it is in /opt/homebrew/bin or /usr/local/bin.",
                reason: .scrcpyNotFound
            )
        }

        let rawAddress = (mode == .tailscale ? tailscaleAddress : wifiAddress)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let target: String?
        if rawAddress.isEmpty {
            target = nil
        } else {
            do {
                target = try normalizeAddress(rawAddress)
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                return .failure(message, reason: .invalidAddress)
            }
        }

        let environment = processEnvironment(adbPath: adbPath)
        let connectTimeout: TimeInterval = mode == .tailscale ? 6 : 5

        // In Wi-Fi mode, start a managed `adb nodaemon server` child process if
        // no server is currently listening so adb inherits Mirandro's macOS
        // Local Network permission from the outset.
        if mode == .wifiIP, target != nil {
            _ = await ensureManagedAdbServer(
                adbPath: adbPath,
                environment: environment,
                forceRestart: false
            )
        }

        var devices = await listDevices(adbPath: adbPath, environment: environment, target: target)
        let preferredSerial = config.preferredSerialOverride?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !preferredSerial.isEmpty,
           let preferredDevice = devices.first(where: { $0.serial == preferredSerial && $0.state == .device }) {
            guard await stopSessionIfNeeded() else {
                return .failure(
                    "A previous scrcpy session is still running. Stop it before starting a new one.",
                    reason: .sessionStopFailed,
                    normalizedAddress: target
                )
            }
            return await startScrcpy(
                scrcpyPath: scrcpyPath,
                adbPath: adbPath,
                serial: preferredDevice.serial,
                normalizedAddress: preferredDevice.isUSB ? target : preferredDevice.serial,
                viaUSB: preferredDevice.isUSB,
                mode: mode,
                config: config,
                successPrefix: "Selected device \(preferredDevice.serial)."
            )
        }

        if let target {
            var targetEntry = devices.first { $0.serial == target }
            var wifiProbeResult: TCPProbeResult?
            var adbConnectOutput = ""
            var adbConnectTimedOut = false
            var shouldRunAdbConnect = targetEntry?.state != .device

            // Pre-flight TCP probe from Mirandro's own process in Wi-Fi mode:
            // triggers the macOS Local Network prompt early and classifies
            // permission denial vs. closed port vs. timeout cleanly.
            if mode == .wifiIP, shouldRunAdbConnect {
                let probe = await probeTCPReachability(to: target, timeout: 2.0, hardTimeout: 3.0)
                wifiProbeResult = probe
                switch probe {
                case .reachable, .otherError:
                    shouldRunAdbConnect = true
                case .connectionRefused, .localNetworkDenied, .noRouteToHost, .timedOut, .invalidAddress:
                    shouldRunAdbConnect = false
                }
            }

            if shouldRunAdbConnect {
                if targetEntry?.state == .offline {
                    _ = await runCommand(
                        executable: adbPath,
                        arguments: ["disconnect", target],
                        environment: environment,
                        timeout: 4
                    )
                }

                var connectOutcome = await runCommand(
                    executable: adbPath,
                    arguments: ["connect", target],
                    environment: environment,
                    timeout: connectTimeout
                )
                adbConnectOutput = connectOutcome.output
                adbConnectTimedOut = connectOutcome.timedOut
                devices = await listDevices(adbPath: adbPath, environment: environment, target: target)
                targetEntry = devices.first { $0.serial == target }

                // If Wi-Fi `adb connect` failed due to a Local Network error or
                // failed even though Mirandro's own TCP probe succeeded, take
                // over the adb server as a managed `adb nodaemon server` child
                // process so it inherits Mirandro's Local Network permission.
                let probeWasReachable: Bool
                if case .reachable = wifiProbeResult {
                    probeWasReachable = true
                } else {
                    probeWasReachable = false
                }

                if mode == .wifiIP,
                   targetEntry?.state != .device,
                   targetEntry?.state != .unauthorized,
                   !ManagedAdbServerBox.shared.isRunning,
                   (probeWasReachable || outputIndicatesLocalNetworkError(adbConnectOutput)) {
                    let startedManaged = await ensureManagedAdbServer(
                        adbPath: adbPath,
                        environment: environment,
                        forceRestart: true
                    )
                    if startedManaged {
                        connectOutcome = await runCommand(
                            executable: adbPath,
                            arguments: ["connect", target],
                            environment: environment,
                            timeout: connectTimeout
                        )
                        adbConnectOutput = connectOutcome.output
                        adbConnectTimedOut = connectOutcome.timedOut
                        devices = await listDevices(adbPath: adbPath, environment: environment, target: target)
                        targetEntry = devices.first { $0.serial == target }
                    }
                }
            }

            if targetEntry?.state == .device {
                guard await stopSessionIfNeeded() else {
                    return .failure(
                        "A previous scrcpy session is still running. Stop it before starting a new one.",
                        reason: .sessionStopFailed,
                        normalizedAddress: target
                    )
                }
                return await startScrcpy(
                    scrcpyPath: scrcpyPath,
                    adbPath: adbPath,
                    serial: target,
                    normalizedAddress: target,
                    viaUSB: false,
                    mode: mode,
                    config: config,
                    successPrefix: "Connected to \(target)."
                )
            }

            if let usbDevice = devices.first(where: { $0.isUSB && $0.state == .device }) {
                let note: String
                if targetEntry?.state == .unauthorized {
                    note = "\(target) is unauthorized; switched to USB device \(usbDevice.serial)."
                } else {
                    note = "Could not connect to \(target); switched to USB device \(usbDevice.serial)."
                }
                guard await stopSessionIfNeeded() else {
                    return .failure(
                        "A previous scrcpy session is still running. Stop it before starting a new one.",
                        reason: .sessionStopFailed,
                        normalizedAddress: target
                    )
                }
                return await startScrcpy(
                    scrcpyPath: scrcpyPath,
                    adbPath: adbPath,
                    serial: usbDevice.serial,
                    normalizedAddress: target,
                    viaUSB: true,
                    mode: mode,
                    config: config,
                    successPrefix: note
                )
            }

            let usbNote = usbDiagnostic(from: devices)

            if targetEntry?.state == .unauthorized {
                return .failure(
                    "Device \(target) was detected but is unauthorized. Unlock your phone and accept the \"Allow USB debugging\" prompt, then try again. \(usbNote)",
                    reason: .unauthorized,
                    normalizedAddress: target
                )
            }

            let failureReason: LaunchFailureReason
            let baseMessage: String
            switch mode {
            case .tailscale:
                failureReason = .connectionFailed
                baseMessage = "Could not connect to \(target) over Tailscale. Make sure Tailscale is running and signed in on both Mac and phone, and that `adb tcpip 5555` is enabled on the phone (re-enable via USB after a reboot)."
            case .wifiIP:
                let classified = classifyWiFiFailure(
                    target: target,
                    probe: wifiProbeResult,
                    adbOutput: adbConnectOutput,
                    adbTimedOut: adbConnectTimedOut
                )
                failureReason = classified.reason
                baseMessage = classified.message
            }

            let primaryErrorMessage = "\(baseMessage) \(usbNote)"

            // Optional Tailscale fallback when Wi-Fi connection fails.
            let trimmedTailscale = tailscaleAddress.trimmingCharacters(in: .whitespacesAndNewlines)
            if mode == .wifiIP, autoFallbackToTailscale, !trimmedTailscale.isEmpty {
                let fallbackResult = await launch(
                    mode: .tailscale,
                    tailscaleAddress: trimmedTailscale,
                    wifiAddress: wifiAddress,
                    config: config,
                    autoFallbackToTailscale: false
                )
                if fallbackResult.succeeded {
                    let fallbackTarget = fallbackResult.normalizedAddress ?? trimmedTailscale
                    return .success(
                        message: "Wi-Fi (\(target)) unavailable; connected via Tailscale (\(fallbackTarget)). \(fallbackResult.message)",
                        normalizedAddress: fallbackResult.normalizedAddress,
                        serial: fallbackResult.connectedSerial ?? fallbackTarget,
                        viaUSB: fallbackResult.connectedViaUSB,
                        connectedMode: fallbackResult.connectedMode ?? .tailscale,
                        logPath: fallbackResult.logPath ?? logPath,
                        scrcpyPID: fallbackResult.scrcpyPID ?? 0,
                        scriptPID: fallbackResult.scriptPID ?? 0,
                        recordPath: fallbackResult.recordPath
                    )
                }
                return .failure(
                    "\(primaryErrorMessage)\n\nTailscale fallback (\(trimmedTailscale)) also failed: \(fallbackResult.message)",
                    reason: failureReason,
                    normalizedAddress: target
                )
            }

            return .failure(
                primaryErrorMessage,
                reason: failureReason,
                normalizedAddress: target
            )
        }

        // No network address configured: auto-detect a ready USB device first.
        if let usbDevice = devices.first(where: { $0.isUSB && $0.state == .device }) {
            guard await stopSessionIfNeeded() else {
                return .failure(
                    "A previous scrcpy session is still running. Stop it before starting a new one.",
                    reason: .sessionStopFailed
                )
            }
            let prefix = mode == .tailscale
                ? "Tailscale address is blank; connected via USB (\(usbDevice.serial))."
                : "Connected via USB (\(usbDevice.serial))."
            return await startScrcpy(
                scrcpyPath: scrcpyPath,
                adbPath: adbPath,
                serial: usbDevice.serial,
                normalizedAddress: nil,
                viaUSB: true,
                mode: mode,
                config: config,
                successPrefix: prefix
            )
        }

        let usbNote = usbDiagnostic(from: devices)
        switch mode {
        case .wifiIP:
            return .failure(
                "No USB device detected and no Wi-Fi IP configured. Connect your phone via USB with USB debugging enabled, or enter a Wi-Fi IP (e.g., 192.168.x.x:5555). \(usbNote)",
                reason: .connectionFailed
            )
        case .tailscale:
            return .failure(
                "Tailscale address is not configured. Enter your phone's Tailscale IP (e.g., 100.x.x.x:5555) or switch to USB / Wi-Fi mode. \(usbNote)",
                reason: .invalidAddress
            )
        }
    }

    /// Applies a new configuration to the running session without changing the
    /// target device.
    static func restartSession(config: SessionConfig) async -> LaunchResult {
        guard let metadata = await activeSession() else {
            return .failure(
                "No active scrcpy session to restart. Start mirroring first.",
                reason: .sessionNotRunning
            )
        }

        await stopSession()
        guard await activeSession() == nil else {
            return .failure(
                "The previous scrcpy session did not stop, so it could not be restarted. Close the scrcpy window and try again.",
                reason: .sessionStopFailed,
                normalizedAddress: metadata.address
            )
        }

        guard let scrcpyPath = resolveBinary("scrcpy") else {
            return .failure(
                "`scrcpy` was not found to restart the session.",
                reason: .scrcpyNotFound,
                normalizedAddress: metadata.address
            )
        }
        guard let adbPath = resolveBinary("adb") else {
            return .failure(
                "`adb` was not found to restart the session.",
                reason: .adbNotFound,
                normalizedAddress: metadata.address
            )
        }

        let mode = ConnectionMode(rawValue: metadata.mode) ?? .wifiIP
        let serial = metadata.serial
        let address = metadata.address ?? serial

        return await startScrcpy(
            scrcpyPath: scrcpyPath,
            adbPath: adbPath,
            serial: serial,
            normalizedAddress: address,
            viaUSB: metadata.viaUSB,
            mode: mode,
            config: config,
            successPrefix: "Session restarted on \(serial)."
        )
    }

    // MARK: scrcpy process lifecycle

    /// Returns the persisted session only when its scrcpy PID is still alive and
    /// its command line still points to scrcpy. A stale PID file is removed.
    static func activeSession() async -> SessionMetadata? {
        guard let metadata = SessionMetadataStore.shared.load() else {
            return nil
        }

        switch await inspectProcess(metadata.scrcpyPID) {
        case .running(let description):
            guard description.contains("scrcpy") else {
                SessionMetadataStore.shared.clear()
                return nil
            }
            return metadata
        case .notRunning:
            SessionMetadataStore.shared.clear()
            return nil
        case .indeterminate:
            // A ps timeout/error is not proof that the managed process died.
            // Preserve its metadata and fail closed until a later probe works.
            return metadata
        }
    }

    /// Pure local liveness probe: `kill(pid, 0)` — no subprocess, no await.
    /// EPERM still counts as alive (the process exists but is not ours).
    static func processIsAlive(_ pid: Int32) -> Bool {
        processExists(pid)
    }

    /// Exit of the `script` wrapper that ran scrcpy with the given PID. The
    /// wrapper mirrors scrcpy's exit status, so a clean 0 means the session
    /// ended normally (its window was closed), while non-zero values or
    /// signals mark a drop. Only wrappers launched by this Mirandro instance
    /// are recorded; adopted sessions return nil and default to "drop".
    static func sessionExitStatus(scriptPID: Int32) -> ScriptExitRecord? {
        ScrcpyProcessStore.shared.exitRecord(forScriptPID: scriptPID)
    }

    /// Gracefully stops scrcpy so the recorder can finalize `.mkv`/`.mp4` files.
    ///
    /// scrcpy receives `SIGTERM` and gets up to ~2.5 seconds to close its
    /// recording before `SIGKILL` is used as a last resort. The `script` wrapper
    /// is cleaned up afterwards. `/tmp/mirandro.pid` is removed only after the
    /// scrcpy process has actually exited.
    static func stopSession() async {
        guard let metadata = SessionMetadataStore.shared.load() else {
            return
        }

        let scrcpyPID = metadata.scrcpyPID
        let initialInspection = await inspectProcess(scrcpyPID)
        if case .indeterminate = initialInspection {
            return
        }
        if case .running(let description) = initialInspection, description.contains("scrcpy") {
            kill(scrcpyPID, SIGTERM)

            let scrcpyDeadline = Date().addingTimeInterval(2.5)
            while processExists(scrcpyPID) && Date() < scrcpyDeadline {
                try? await Task.sleep(for: .milliseconds(80))
            }

            if processExists(scrcpyPID) {
                kill(scrcpyPID, SIGKILL)
                let killDeadline = Date().addingTimeInterval(0.4)
                while processExists(scrcpyPID) && Date() < killDeadline {
                    try? await Task.sleep(for: .milliseconds(50))
                }
            }
        }

        // Never orphan a survivor by deleting the only metadata that can manage
        // it. The caller will see the active session and abort any replacement.
        switch await inspectProcess(scrcpyPID) {
        case .running(let description) where description.contains("scrcpy"):
            return
        case .indeterminate:
            return
        case .running, .notRunning:
            break
        }

        let scriptPID = metadata.scriptPID
        if scriptPID > 0,
           scriptPID != scrcpyPID,
           processExists(scriptPID),
           await isScriptProcess(scriptPID) {
            kill(scriptPID, SIGTERM)

            let wrapperDeadline = Date().addingTimeInterval(0.5)
            while processExists(scriptPID) && Date() < wrapperDeadline {
                try? await Task.sleep(for: .milliseconds(50))
            }

            if processExists(scriptPID) {
                kill(scriptPID, SIGKILL)
            }
        }

        SessionMetadataStore.shared.clear()
    }

    private static func stopSessionIfNeeded() async -> Bool {
        if await activeSession() != nil {
            await stopSession()
        }
        return await activeSession() == nil
    }

    private static func startScrcpy(
        scrcpyPath: String,
        adbPath: String,
        serial: String,
        normalizedAddress: String?,
        viaUSB: Bool,
        mode: ConnectionMode,
        config: SessionConfig,
        successPrefix: String
    ) async -> LaunchResult {
        let fileManager = FileManager.default
        let logURL = URL(fileURLWithPath: logPath)

        if !fileManager.fileExists(atPath: logPath) {
            fileManager.createFile(atPath: logPath, contents: nil)
        }

        guard let truncateHandle = try? FileHandle(forWritingTo: logURL) else {
            return .failure(
                "Could not open log file \(logPath) for scrcpy.",
                reason: .scrcpyLaunchFailed,
                normalizedAddress: normalizedAddress,
                logPath: logPath
            )
        }
        try? truncateHandle.truncate(atOffset: 0)
        try? truncateHandle.close()

        var recordURL: URL?
        if config.recordEnabled {
            let url = config.resolvedRecordURL()
            do {
                try fileManager.createDirectory(
                    at: url.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
            } catch {
                return .failure(
                    "Could not create recordings folder \(url.deletingLastPathComponent().path): \(error.localizedDescription)",
                    reason: .recordingSetupFailed,
                    normalizedAddress: normalizedAddress,
                    logPath: logPath
                )
            }
            recordURL = url
        }

        // `script` gives scrcpy a pseudo-terminal and flushes every write to the
        // log file. No Pipe is used, so closing Mirandro (Cmd+Q) cannot break
        // scrcpy's stdout and kill the session.
        let arguments = ["-q", "-F", logPath, scrcpyPath]
            + scrcpyArguments(serial: serial, config: config, recordURL: recordURL)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: scriptBinaryPath)
        process.arguments = arguments
        process.environment = processEnvironment(adbPath: adbPath)

        let nullDevice = FileHandle.nullDevice
        process.standardInput = nullDevice
        process.standardOutput = nullDevice
        process.standardError = nullDevice

        let processID = UUID()
        ScrcpyProcessStore.shared.register(id: processID, process: process)
        // The `script` wrapper mirrors scrcpy's exit status (verified on
        // macOS: clean exit 0, device disconnect 2, signal deaths 9/15…), so
        // recording it lets the store tell a user-closed window from a drop.
        process.terminationHandler = { terminated in
            ScrcpyProcessStore.shared.recordExit(
                scriptPID: terminated.processIdentifier,
                status: terminated.terminationStatus,
                wasSignal: terminated.terminationReason == .uncaughtSignal
            )
            ScrcpyProcessStore.shared.finish(id: processID)
        }

        do {
            try process.run()
        } catch {
            ScrcpyProcessStore.shared.finish(id: processID)
            return .failure(
                "Failed to launch scrcpy via `script`: \(error.localizedDescription)",
                reason: .scrcpyLaunchFailed,
                normalizedAddress: normalizedAddress,
                logPath: logPath
            )
        }

        let scriptPID = process.processIdentifier

        // The scrcpy PID is the direct child of `script`. Poll briefly because
        // `script` needs a moment to fork the child.
        var scrcpyPID: Int32?
        for _ in 0..<12 {
            scrcpyPID = await findScrcpyPID(parent: scriptPID)
            if scrcpyPID != nil { break }
            if !processExists(scriptPID) { break }
            try? await Task.sleep(for: .milliseconds(150))
        }

        guard let scrcpyPID else {
            let detail = lastLogLine() ?? "no details in \(logPath)"
            if processExists(scriptPID) {
                kill(scriptPID, SIGTERM)
            }
            ScrcpyProcessStore.shared.finish(id: processID)
            return .failure(
                "scrcpy failed to start or exited immediately: \(detail)",
                reason: .scrcpyLaunchFailed,
                normalizedAddress: normalizedAddress,
                logPath: logPath
            )
        }

        // A launch that cannot connect usually exits almost immediately.
        try? await Task.sleep(for: .milliseconds(600))
        if !processExists(scrcpyPID) {
            let detail = lastLogLine() ?? "no details in \(logPath)"
            if processExists(scriptPID) {
                kill(scriptPID, SIGTERM)
            }
            return .failure(
                "scrcpy exited immediately: \(detail)",
                reason: .scrcpyLaunchFailed,
                normalizedAddress: normalizedAddress,
                logPath: logPath
            )
        }

        let metadata = SessionMetadata(
            scrcpyPID: scrcpyPID,
            scriptPID: scriptPID,
            mode: mode.rawValue,
            serial: serial,
            address: normalizedAddress,
            viaUSB: viaUSB,
            isRecording: config.recordEnabled,
            recordPath: recordURL?.path,
            launchedAppName: config.startAppPackage == nil ? nil : config.startAppName ?? config.startAppPackage,
            launchedAt: Date()
        )
        SessionMetadataStore.shared.save(metadata)

        var message = "\(successPrefix) scrcpy log: \(logPath)"
        if let recordURL {
            message += " Recording: \(recordURL.path)"
        }

        return .success(
            message: message,
            normalizedAddress: normalizedAddress,
            serial: serial,
            viaUSB: viaUSB,
            connectedMode: mode,
            logPath: logPath,
            scrcpyPID: scrcpyPID,
            scriptPID: scriptPID,
            recordPath: recordURL?.path
        )
    }

    private static func findScrcpyPID(parent scriptPID: Int32) async -> Int32? {
        for pid in childPIDs(of: scriptPID) {
            if let path = processExecutablePath(pid), path.contains("scrcpy") {
                return pid
            }
        }

        let environment = ProcessInfo.processInfo.environment
        let pgrepPath = resolveBinary("pgrep") ?? "/usr/bin/pgrep"

        let direct = await runCommand(
            executable: pgrepPath,
            arguments: ["-P", "\(scriptPID)", "scrcpy"],
            environment: environment,
            timeout: 2
        )
        if let pid = pids(in: direct.output).first {
            return pid
        }

        // Fallback 1: inspect every direct child of `script`.
        let children = await runCommand(
            executable: pgrepPath,
            arguments: ["-P", "\(scriptPID)"],
            environment: environment,
            timeout: 2
        )
        for pid in pids(in: children.output) where await isScrcpyProcess(pid) {
            return pid
        }

        // Never adopt a newest system-wide scrcpy PID: it may belong to another
        // launcher and must not be terminated through Mirandro's metadata.
        return nil
    }

    private static func processExecutablePath(_ pid: Int32) -> String? {
        guard pid > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(decoding: buffer.prefix(Int(length)), as: UTF8.self)
    }

    private static func childPIDs(of parentPID: Int32) -> [Int32] {
        guard parentPID > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: 64)
        let bytes = pids.withUnsafeMutableBytes { rawBuffer -> Int32 in
            guard let base = rawBuffer.baseAddress else { return -1 }
            return proc_listpids(UInt32(PROC_PPID_ONLY), UInt32(parentPID), base, Int32(rawBuffer.count))
        }
        guard bytes > 0 else { return [] }
        let count = min(pids.count, Int(bytes) / MemoryLayout<pid_t>.stride)
        return pids.prefix(count).filter { $0 > 0 }
    }

    private static func pids(in output: String) -> [Int32] {
        output.split(whereSeparator: \.isNewline).compactMap { line in
            Int32(line.trimmingCharacters(in: .whitespaces))
        }
    }

    private static func processExists(_ pid: Int32) -> Bool {
        guard pid > 0 else { return false }
        if kill(pid, 0) == 0 {
            return true
        }
        return errno == EPERM
    }

    private enum ProcessInspection {
        case notRunning
        case running(String)
        case indeterminate
    }

    private static func inspectProcess(_ pid: Int32) async -> ProcessInspection {
        guard processExists(pid) else { return .notRunning }
        if let path = processExecutablePath(pid), !path.isEmpty {
            return .running(path)
        }
        let result = await runCommand(
            executable: "/bin/ps",
            arguments: ["-p", "\(pid)", "-o", "comm=,args="],
            environment: ProcessInfo.processInfo.environment,
            timeout: 2
        )
        guard result.exitCode == 0, !result.timedOut, result.launchError == nil else {
            return processExists(pid) ? .indeterminate : .notRunning
        }

        let description = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        if description.isEmpty {
            return processExists(pid) ? .indeterminate : .notRunning
        }
        return .running(description)
    }

    private static func isScrcpyProcess(_ pid: Int32) async -> Bool {
        guard case .running(let description) = await inspectProcess(pid) else { return false }
        return description.contains("scrcpy")
    }

    private static func isScriptProcess(_ pid: Int32) async -> Bool {
        guard case .running(let description) = await inspectProcess(pid) else { return false }
        return description.contains("/script") || description.contains("script")
    }

    private static func lastLogLine() -> String? {
        guard let data = FileManager.default.contents(atPath: logPath), !data.isEmpty else {
            return nil
        }
        let text = String(decoding: data, as: UTF8.self)
        return text.split(whereSeparator: \.isNewline)
            .last
            .map { String($0).trimmingCharacters(in: .whitespaces) }
    }

    // MARK: Telemetry & latency

    static func makeTelemetryMonitor() -> ScrcpyTelemetryMonitor {
        ScrcpyTelemetryMonitor(logPath: logPath)
    }

    /// True when the current scrcpy log shows a video encoder/codec failure.
    ///
    /// scrcpy's log is truncated at every launch, so any match is fresh.
    /// scrcpy marks failures with an uppercase "ERROR"; normal operation
    /// only ever logs "INFO"/"WARN" lines.
    static func logShowsVideoEncoderFailure() -> Bool {
        guard let data = FileManager.default.contents(atPath: logPath), !data.isEmpty else {
            return false
        }
        let text = ScrcpyTelemetryParser.clean(String(decoding: data, as: UTF8.self))
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = String(rawLine)
            guard line.contains("ERROR") else { continue }
            let lower = line.lowercased()
            if lower.contains("encoder")
                || lower.contains("codec")
                || lower.contains("encoding") {
                return true
            }
        }
        return false
    }

    // MARK: Managed adb server & Wi-Fi pre-flight diagnostics

    /// Ensures a managed `adb nodaemon server` child process owned by Mirandro
    /// is running so it inherits macOS Local Network permission.
    ///
    /// - When `forceRestart` is false, an already-healthy server (managed or
    ///   external) is left untouched and no duplicate server is ever spawned.
    /// - When `forceRestart` is true, an external server is stopped via
    ///   `adb kill-server` and replaced by Mirandro's child server; if
    ///   Mirandro's own managed server is already healthy, it is reused.
    @discardableResult
    static func ensureManagedAdbServer(
        adbPath: String,
        environment: [String: String],
        forceRestart: Bool
    ) async -> Bool {
        await ManagedAdbServerCoordinator.shared.ensureServer(
            adbPath: adbPath,
            environment: environment,
            forceRestart: forceRestart
        )
    }

    /// Synchronously stops Mirandro's managed `adb nodaemon server` child
    /// process on app exit (`applicationWillTerminate`) without hanging.
    static func shutdownManagedAdbServer() {
        ManagedAdbServerBox.shared.stopSynchronously()
    }

    static func adbServerPort(from environment: [String: String]) -> UInt16 {
        if let raw = environment["ANDROID_ADB_SERVER_PORT"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           let parsed = UInt16(raw),
           parsed > 0 {
            return parsed
        }
        return 5037
    }

    static func isAdbServerListening(port: UInt16) async -> Bool {
        if case .reachable = await probeTCPReachability(
            to: "127.0.0.1:\(port)",
            timeout: 0.35,
            hardTimeout: 0.8
        ) {
            return true
        }
        return false
    }

    private static func outputIndicatesLocalNetworkError(_ output: String) -> Bool {
        let lower = output.lowercased()
        return lower.contains("no route to host")
            || lower.contains("operation not permitted")
            || lower.contains("permission denied")
            || lower.contains("host is down")
            || lower.contains("network is unreachable")
    }

    private static func classifyWiFiFailure(
        target: String,
        probe: TCPProbeResult?,
        adbOutput: String,
        adbTimedOut: Bool
    ) -> (reason: LaunchFailureReason, message: String) {
        let port = hostAndPort(from: target)?.1 ?? 5555
        let settingsHint = "Check System Settings > Privacy & Security > Local Network and make sure Mirandro is enabled."

        if outputIndicatesLocalNetworkError(adbOutput) {
            return (
                .localNetworkDenied,
                "Could not reach \(target) over the local network (No route to host / permission denied). \(settingsHint) Also confirm your Mac and phone are on the same Wi-Fi network without AP isolation."
            )
        }

        if let probe {
            switch probe {
            case .localNetworkDenied:
                return (
                    .localNetworkDenied,
                    "macOS blocked local network access to \(target). \(settingsHint)"
                )
            case .noRouteToHost:
                return (
                    .localNetworkDenied,
                    "No route to host for \(target). This usually means macOS Local Network access is denied or the phone is on a different subnet. \(settingsHint) Also verify the IP address and that both devices share the same Wi-Fi network."
                )
            case .connectionRefused:
                return (
                    .connectionFailed,
                    "Connection refused by \(target). The phone is reachable on Wi-Fi, but ADB over TCP/IP is not listening on port \(port). Connect via USB and click \"Enable TCP/IP\" (or run `adb tcpip \(port)`)."
                )
            case .timedOut:
                return (
                    .connectionFailed,
                    "Connection to \(target) timed out. Verify the IP address, confirm your Mac and phone are on the same Wi-Fi network without AP isolation, and make sure `adb tcpip \(port)` is enabled. If macOS prompted for Local Network access, allow Mirandro in System Settings > Privacy & Security > Local Network and try again."
                )
            case .reachable:
                let detail = adbOutput.trimmingCharacters(in: .whitespacesAndNewlines)
                if adbTimedOut {
                    return (
                        .connectionFailed,
                        "The phone at \(target) responded on port \(port), but `adb connect` timed out. Try again or reconnect via USB."
                    )
                }
                if !detail.isEmpty {
                    return (
                        .connectionFailed,
                        "The phone at \(target) is reachable on port \(port), but ADB could not connect: \(detail)."
                    )
                }
                return (
                    .connectionFailed,
                    "The phone at \(target) is reachable on port \(port), but ADB did not complete the connection. Check USB debugging authorization on the phone and try again."
                )
            case .invalidAddress:
                return (
                    .invalidAddress,
                    "Invalid Wi-Fi address: \(target)."
                )
            case .otherError(_, let detail):
                return (
                    .connectionFailed,
                    "Could not connect to \(target) (\(detail)). Verify the IP address, ensure Mac and phone are on the same Wi-Fi network, and make sure `adb tcpip \(port)` is enabled via USB."
                )
            }
        }

        return (
            .connectionFailed,
            "Could not connect to \(target). Verify the IP address, ensure Mac and phone are on the same Wi-Fi network without AP isolation, and make sure `adb tcpip \(port)` is enabled via USB."
        )
    }

    /// Runs a short non-blocking TCP connect probe directly from Mirandro's own
    /// process so macOS triggers the Local Network prompt early and reports the
    /// underlying socket error cleanly.
    static func probeTCPReachability(
        to address: String,
        timeout: TimeInterval = 2.0,
        hardTimeout: TimeInterval = 3.0
    ) async -> TCPProbeResult {
        guard let (host, port) = hostAndPort(from: address) else {
            return .invalidAddress
        }

        let boundedTimeout = max(0.05, timeout)
        let boundedHardTimeout = max(boundedTimeout + 0.05, hardTimeout)

        return await withCheckedContinuation { continuation in
            let state = OnceContinuation<TCPProbeResult>(continuation)
            DispatchQueue.global(qos: .utility).async {
                state.resume(
                    tcpConnectProbe(
                        host: host,
                        port: port,
                        timeout: boundedTimeout
                    )
                )
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + boundedHardTimeout) {
                state.resume(.timedOut)
            }
        }
    }

    /// Non-blocking TCP connect probe to the adb target.
    ///
    /// The blocking POSIX connect runs on a background queue. Returns the
    /// round-trip time in milliseconds, or `nil` when the target is unreachable
    /// within `timeout` (default ~1.2 seconds).
    ///
    /// `hardTimeout` is the outer guarantee: no matter what the blocking work
    /// does (a resolver or socket wedged after a system wake), the continuation
    /// is always resumed by then, so a caller awaiting it can never stall.
    static func measureTCPLatency(
        to address: String,
        timeout: TimeInterval = 1.2,
        hardTimeout: TimeInterval = 2.5
    ) async -> Double? {
        if case .reachable(let latencyMs) = await probeTCPReachability(
            to: address,
            timeout: timeout,
            hardTimeout: hardTimeout
        ) {
            return latencyMs
        }
        return nil
    }

    /// Distinguishes a quiet screen from actual congestion.
    ///
    /// - FPS low/0 with a normal ping is just a static screen.
    /// - Skipped frames or a high ping means frames are starting to drop.
    /// - Missing latency or a very high ping means the link is slow/down.
    static func connectionHealth(
        telemetry: ScrcpyTelemetry,
        latencyMilliseconds: Double?
    ) -> ConnectionHealth {
        guard let latency = latencyMilliseconds else {
            return .slowOrDisconnected
        }
        if latency >= 800 {
            return .slowOrDisconnected
        }
        if telemetry.skippedFrames > 0 {
            return .dropping
        }
        if latency >= 300 {
            return .dropping
        }
        return .steady
    }

    private static func hostAndPort(from address: String) -> (String, UInt16)? {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let host: String
        let portText: String

        if let colon = trimmed.lastIndex(of: ":") {
            host = String(trimmed[..<colon])
            portText = String(trimmed[trimmed.index(after: colon)...])
        } else {
            host = trimmed
            portText = "5555"
        }

        guard !host.isEmpty, let port = UInt16(portText), port > 0 else {
            return nil
        }
        return (host, port)
    }

    private static func classifySocketErrno(_ code: Int32) -> TCPProbeResult {
        switch code {
        case EPERM, EACCES:
            return .localNetworkDenied(errnoCode: code)
        case EHOSTUNREACH, ENETUNREACH, EHOSTDOWN:
            return .noRouteToHost(errnoCode: code)
        case ECONNREFUSED:
            return .connectionRefused
        case ETIMEDOUT:
            return .timedOut
        default:
            let detail = String(cString: strerror(code))
            return .otherError(errnoCode: code, detail: detail)
        }
    }

    private static func tcpConnectProbe(
        host: String,
        port: UInt16,
        timeout: TimeInterval
    ) -> TCPProbeResult {
        var hints = addrinfo(
            ai_flags: AI_ADDRCONFIG,
            ai_family: AF_UNSPEC,
            ai_socktype: SOCK_STREAM,
            ai_protocol: IPPROTO_TCP,
            ai_addrlen: 0,
            ai_canonname: nil,
            ai_addr: nil,
            ai_next: nil
        )

        var result: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, String(port), &hints, &result) == 0,
              let head = result else {
            return .invalidAddress
        }
        defer { freeaddrinfo(head) }

        let overallStart = DispatchTime.now().uptimeNanoseconds
        let deadline = overallStart + UInt64(timeout * 1_000_000_000)
        var lastFailure: TCPProbeResult = .timedOut

        var pointer: UnsafeMutablePointer<addrinfo>? = head
        while let info = pointer {
            let fd = socket(info.pointee.ai_family, info.pointee.ai_socktype, info.pointee.ai_protocol)
            if fd >= 0 {
                defer { close(fd) }

                let flags = fcntl(fd, F_GETFL, 0)
                if flags >= 0 {
                    _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
                }

                let start = DispatchTime.now().uptimeNanoseconds
                let connectResult = connect(fd, info.pointee.ai_addr, info.pointee.ai_addrlen)
                if connectResult == 0 {
                    let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
                    return .reachable(latencyMs: ms)
                }

                let initialErrno = errno
                if initialErrno == EINPROGRESS {
                    while true {
                        let now = DispatchTime.now().uptimeNanoseconds
                        guard now < deadline else {
                            lastFailure = .timedOut
                            break
                        }

                        let remainingNs = deadline - now
                        let remainingMs = Int32(min(max(remainingNs / 1_000_000, 1), UInt64(Int32.max)))
                        var descriptor = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
                        let pollResult = poll(&descriptor, 1, remainingMs)

                        if pollResult < 0 {
                            let pollErrno = errno
                            if pollErrno == EINTR {
                                continue
                            }
                            lastFailure = classifySocketErrno(pollErrno)
                            break
                        }
                        if pollResult == 0 {
                            lastFailure = .timedOut
                            break
                        }

                        var socketError: Int32 = 0
                        var length = socklen_t(MemoryLayout<Int32>.size)
                        let optionResult = getsockopt(
                            fd,
                            SOL_SOCKET,
                            SO_ERROR,
                            &socketError,
                            &length
                        )
                        if optionResult == 0 && socketError == 0 {
                            let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
                            return .reachable(latencyMs: ms)
                        }
                        if optionResult == 0 {
                            lastFailure = classifySocketErrno(socketError)
                        } else {
                            lastFailure = classifySocketErrno(errno)
                        }
                        break
                    }
                } else {
                    lastFailure = classifySocketErrno(initialErrno)
                }
            }
            pointer = info.pointee.ai_next
        }

        return lastFailure
    }

    // MARK: Device listing and discovery

    static func listAdbDevices() async -> [AdbDevice] {
        guard let adbPath = resolveBinary("adb") else { return [] }
        let result = await runCommand(
            executable: adbPath,
            arguments: ["devices", "-l"],
            environment: processEnvironment(adbPath: adbPath),
            timeout: 5
        )
        return parseDevices(result.output)
    }

    static func cleanupOfflineDevices() async -> ActionResult {
        guard let adbPath = resolveBinary("adb") else {
            return .failure("`adb` was not found, so offline connections could not be cleaned.")
        }

        let environment = processEnvironment(adbPath: adbPath)
        let devices = await listAdbDevices()
        let stale = devices.filter { $0.state == .offline && !$0.isUSB }
        guard !stale.isEmpty else {
            return .success("No offline connections")
        }

        var failures: [String] = []
        for device in stale {
            let result = await runCommand(
                executable: adbPath,
                arguments: ["disconnect", device.serial],
                environment: environment,
                timeout: 4
            )
            if result.exitCode != 0 || result.timedOut || result.launchError != nil {
                failures.append(device.serial)
            }
        }

        let cleanedCount = stale.count - failures.count
        if failures.isEmpty {
            return .success("Cleaned \(cleanedCount) offline connection\(cleanedCount == 1 ? "" : "s")")
        }
        if cleanedCount > 0 {
            return .failure("Cleaned \(cleanedCount) offline; \(failures.count) failed: \(failures.joined(separator: ", "))")
        }
        return .failure("Failed to clean offline connections: \(failures.joined(separator: ", "))")
    }

    static func fetchCameras(serial: String? = nil) async -> CameraListResult {
        guard let scrcpyPath = resolveBinary("scrcpy") else {
            return .failure("`scrcpy` was not found.")
        }
        guard let adbPath = resolveBinary("adb") else {
            return .failure("`adb` was not found.")
        }

        let resolvedSerial: String
        switch await serialForDiscovery(serial) {
        case .success(let value): resolvedSerial = value
        case .failure(let message): return .failure(message)
        }

        let result = await runCommand(
            executable: scrcpyPath,
            arguments: ["-s", resolvedSerial, "--list-cameras"],
            environment: processEnvironment(adbPath: adbPath),
            timeout: 6
        )
        if result.timedOut {
            return .failure("Loading cameras timed out after 6 seconds.")
        }
        if let launchError = result.launchError {
            return .failure("Failed to run scrcpy: \(launchError)")
        }
        guard result.exitCode == 0 else {
            let detail = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
            return .failure(detail.isEmpty ? "Failed to load camera list." : "Failed to load camera list: \(detail)")
        }
        return .success(parseCameraList(result.output))
    }

    static func fetchCameraSizes(serial: String? = nil) async -> [String] {
        guard let scrcpyPath = resolveBinary("scrcpy"),
              let adbPath = resolveBinary("adb") else {
            return []
        }
        let resolvedSerial: String
        switch await serialForDiscovery(serial) {
        case .success(let value): resolvedSerial = value
        case .failure: return []
        }

        let result = await runCommand(
            executable: scrcpyPath,
            arguments: ["-s", resolvedSerial, "--list-camera-sizes"],
            environment: processEnvironment(adbPath: adbPath),
            timeout: 6
        )
        guard result.exitCode == 0, !result.timedOut, result.launchError == nil else {
            return []
        }

        let pattern = #"\b\d{2,5}x\d{2,5}\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let text = ScrcpyTelemetryParser.clean(result.output)
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        var seen = Set<String>()
        return regex.matches(in: text, range: range).compactMap { match in
            guard let swiftRange = Range(match.range, in: text) else { return nil }
            let size = String(text[swiftRange])
            return seen.insert(size).inserted ? size : nil
        }
    }

    static func fetchDisplays(serial: String? = nil) async -> DisplayListResult {
        guard let scrcpyPath = resolveBinary("scrcpy") else {
            return .failure("`scrcpy` was not found.")
        }
        guard let adbPath = resolveBinary("adb") else {
            return .failure("`adb` was not found.")
        }

        let resolvedSerial: String
        switch await serialForDiscovery(serial) {
        case .success(let value): resolvedSerial = value
        case .failure(let message): return .failure(message)
        }

        let result = await runCommand(
            executable: scrcpyPath,
            arguments: ["-s", resolvedSerial, "--list-displays"],
            environment: processEnvironment(adbPath: adbPath),
            timeout: 6
        )
        if result.timedOut {
            return .failure("Loading displays timed out after 6 seconds.")
        }
        if let launchError = result.launchError {
            return .failure("Failed to run scrcpy: \(launchError)")
        }
        guard result.exitCode == 0 else {
            let detail = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
            return .failure(detail.isEmpty ? "Failed to load display list." : "Failed to load display list: \(detail)")
        }
        return .success(parseDisplayList(result.output))
    }

    /// Parses `scrcpy --list-displays`, for example
    /// `    --display-id=0    (1080x2640)`.
    private static func parseDisplayList(_ output: String) -> [DisplayInfo] {
        let text = ScrcpyTelemetryParser.clean(output)
        var displays: [DisplayInfo] = []
        var seen = Set<Int>()

        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = String(rawLine)
            guard let idText = firstCapture(#"--display-id=(\d+)"#, in: line),
                  let displayId = Int(idText),
                  seen.insert(displayId).inserted else {
                continue
            }
            let size = firstCapture(#"\b(\d{2,5}x\d{2,5})\b"#, in: line)
            displays.append(DisplayInfo(id: displayId, size: size))
        }
        return displays
    }

    static func fetchInstalledApps(serial: String? = nil) async -> AppListResult {
        guard let adbPath = resolveBinary("adb") else {
            return .failure("`adb` was not found.")
        }
        let resolvedSerial: String
        switch await serialForDiscovery(serial) {
        case .success(let value): resolvedSerial = value
        case .failure(let message): return .failure(message)
        }

        let environment = processEnvironment(adbPath: adbPath)
        var scrcpyDetail = "--list-apps option unavailable"
        if let scrcpyPath = resolveBinary("scrcpy") {
            let result = await runCommand(
                executable: scrcpyPath,
                arguments: ["-s", resolvedSerial, "--list-apps"],
                environment: environment,
                timeout: 8
            )
            let apps = parseAppList(result.output)
            if result.exitCode == 0, !result.timedOut, result.launchError == nil, !apps.isEmpty {
                return .success(apps, source: "scrcpy")
            }
            if result.timedOut {
                scrcpyDetail = "scrcpy timed out"
            } else if let launchError = result.launchError {
                scrcpyDetail = launchError
            } else {
                scrcpyDetail = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        // Package-manager fallback is intentionally limited to third-party apps.
        let fallback = await runCommand(
            executable: adbPath,
            arguments: ["-s", resolvedSerial, "shell", "pm", "list", "packages", "-3"],
            environment: environment,
            timeout: 8
        )
        let packages = fallback.output.split(whereSeparator: \.isNewline).compactMap { rawLine -> String? in
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard line.hasPrefix("package:") else { return nil }
            let package = String(line.dropFirst("package:".count))
            return package.isEmpty ? nil : package
        }
        if fallback.exitCode == 0, !fallback.timedOut, fallback.launchError == nil {
            let apps = packages.map { InstalledApp(name: $0, packageName: $0) }
            if !apps.isEmpty {
                return .success(apps, source: "adb")
            }
            return .failure("No third-party apps detected. scrcpy: \(scrcpyDetail)")
        }

        let adbDetail = fallback.output.trimmingCharacters(in: .whitespacesAndNewlines)
        return .failure("Failed to load app list. scrcpy: \(scrcpyDetail). adb: \(adbDetail)")
    }

    private static func serialForDiscovery(_ serial: String?) async -> DeviceSerialResolution {
        let trimmed = serial?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? await resolveDeviceSerial() : .success(trimmed)
    }

    private static func parseCameraList(_ output: String) -> [CameraInfo] {
        let text = ScrcpyTelemetryParser.clean(output)
        var cameras: [CameraInfo] = []
        var seen = Set<String>()

        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = String(rawLine)
            guard let id = firstCapture(#"--camera-id=([^\s]+)"#, in: line),
                  seen.insert(id).inserted else {
                continue
            }
            var details = line
                .replacingOccurrences(of: "--camera-id=\(id)", with: "")
                .replacingOccurrences(of: "[server] INFO:", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            while details.first == "-" || details.first == "•" {
                details = String(details.dropFirst()).trimmingCharacters(in: .whitespaces)
            }
            cameras.append(CameraInfo(id: id, details: details))
        }
        return cameras
    }

    private static func parseAppList(_ output: String) -> [InstalledApp] {
        let text = ScrcpyTelemetryParser.clean(output)
        let pattern = #"\(([A-Za-z0-9_]+(?:\.[A-Za-z0-9_]+)+)\)\s*$"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        var apps: [InstalledApp] = []
        var seen = Set<String>()

        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = String(rawLine)
                .replacingOccurrences(of: "[server] INFO:", with: "")
                .trimmingCharacters(in: .whitespaces)
            let range = NSRange(line.startIndex..<line.endIndex, in: line)
            guard let match = regex.firstMatch(in: line, range: range),
                  let packageRange = Range(match.range(at: 1), in: line),
                  let fullRange = Range(match.range, in: line) else {
                continue
            }
            let package = String(line[packageRange])
            guard seen.insert(package).inserted else { continue }

            var name = String(line[..<fullRange.lowerBound])
                .trimmingCharacters(in: .whitespaces)
            while name.first == "-" || name.first == "*" || name.first == "•" {
                name = String(name.dropFirst()).trimmingCharacters(in: .whitespaces)
            }
            apps.append(InstalledApp(name: name.isEmpty ? package : name, packageName: package))
        }
        return apps.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private static func firstCapture(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              let swiftRange = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return String(text[swiftRange])
    }

    private static func listDevices(
        adbPath: String,
        environment: [String: String],
        target: String? = nil
    ) async -> [AdbDevice] {
        let result = await runCommand(
            executable: adbPath,
            arguments: ["devices", "-l"],
            environment: environment,
            timeout: 5
        )
        return parseDevices(result.output, target: target)
    }

    // MARK: Device targeting

    /// Resolves exactly one `device`-state serial before running any adb
    /// command. Order: explicit preference, live scrcpy session, saved target
    /// address, then an active USB device. Ambiguous multi-device output is
    /// never used implicitly.
    static func resolveDeviceSerial(preferred: String? = nil) async -> DeviceSerialResolution {
        guard let adbPath = resolveBinary("adb") else {
            return .failure(
                "`adb` was not found. Install it via `brew install scrcpy` (or `brew install android-platform-tools`)."
            )
        }

        let environment = processEnvironment(adbPath: adbPath)
        let devices = await listDevices(adbPath: adbPath, environment: environment)
        let activeSerials = Set(devices.filter { $0.state == .device }.map(\.serial))

        var candidates: [String] = []
        if let preferred = preferred?.trimmingCharacters(in: .whitespacesAndNewlines),
           !preferred.isEmpty {
            candidates.append(preferred)
        }
        let defaults = UserDefaults.standard
        if let selected = defaults.string(forKey: "preferredSerialOverride")?.trimmingCharacters(in: .whitespacesAndNewlines),
           !selected.isEmpty {
            candidates.append(selected)
        }
        if let metadata = await activeSession(), !metadata.serial.isEmpty {
            candidates.append(metadata.serial)
        }

        let activeMode = defaults.string(forKey: "connectionModeRaw")
            ?? ConnectionMode.wifiIP.rawValue
        let addressKeys: [(key: String, fallback: String)]
        if activeMode == ConnectionMode.tailscale.rawValue {
            addressKeys = [
                ("tailscaleAddress", defaultTailscaleAddress),
                ("wifiAddress", defaultWifiAddress)
            ]
        } else {
            addressKeys = [
                ("wifiAddress", defaultWifiAddress),
                ("tailscaleAddress", defaultTailscaleAddress)
            ]
        }
        for entry in addressKeys {
            let raw = defaults.string(forKey: entry.key) ?? entry.fallback
            if let normalized = try? normalizeAddress(raw) {
                candidates.append(normalized)
            }
        }

        for candidate in candidates where activeSerials.contains(candidate) {
            return .success(candidate)
        }

        if let usbDevice = devices.first(where: { $0.isUSB && $0.state == .device }) {
            return .success(usbDevice.serial)
        }

        return .failure(noDeviceMessage)
    }

    /// `~/Pictures/Mirandro`, the one-click screenshot destination.
    static func screenshotsDirectory() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Pictures", isDirectory: true)
            .appendingPathComponent("Mirandro", isDirectory: true)
    }

    // MARK: Screenshot

    /// Captures a PNG through `adb exec-out screencap -p` without any pty or
    /// UTF-8 conversion, validates the PNG signature, saves it under
    /// `~/Pictures/Mirandro`, and returns the raw bytes for the clipboard.
    static func captureScreenshot(serial: String? = nil) async -> ScreenshotResult {
        guard let adbPath = resolveBinary("adb") else {
            return .failure(
                "`adb` was not found. Install it via `brew install scrcpy` (or `brew install android-platform-tools`)."
            )
        }

        let resolvedSerial: String
        switch await resolveDeviceSerial(preferred: serial) {
        case .success(let value):
            resolvedSerial = value
        case .failure(let message):
            return .failure(message)
        }

        let outcome = await runCapturingBinaryOutput(
            executable: adbPath,
            arguments: ["-s", resolvedSerial, "exec-out", "screencap", "-p"],
            environment: processEnvironment(adbPath: adbPath),
            timeout: 8
        )

        if let launchError = outcome.launchError {
            return .failure("Failed to run adb screencap: \(launchError)")
        }
        if outcome.timedOut {
            return .failure("Screenshot timed out after 8 seconds. Check the phone connection and try again.")
        }
        guard outcome.exitCode == 0 else {
            let detail = String(decoding: outcome.stderr, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if detail.isEmpty {
                return .failure("adb screencap failed with code \(outcome.exitCode).")
            }
            return .failure("adb screencap failed: \(detail)")
        }

        let signature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        let signatureData = Data(signature)
        guard let signatureRange = outcome.stdout.range(of: signatureData) else {
            return .failure(
                "screencap output is not a valid PNG. Make sure the phone display is awake and try again."
            )
        }
        // Some Android builds prepend a multi-display warning on stdout before
        // the binary PNG stream. Keep only the PNG payload from its signature.
        let pngData = outcome.stdout.subdata(in: signatureRange.lowerBound..<outcome.stdout.count)

        let directory = screenshotsDirectory()
        do {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        } catch {
            return .failure(
                "Could not create screenshots folder \(directory.path): \(error.localizedDescription)"
            )
        }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyyMMdd-HHmmss"

        let filename = "mirandro-\(formatter.string(from: Date())).png"
        let fileURL = directory.appendingPathComponent(filename)

        do {
            try pngData.write(to: fileURL, options: .atomic)
        } catch {
            return .failure(
                "Screenshot captured but failed to save to \(fileURL.path): \(error.localizedDescription)"
            )
        }

        return .success(
            message: "Screenshot saved to \(fileURL.path)",
            fileURL: fileURL,
            pngData: pngData
        )
    }

    // MARK: File transfer

    /// Pushes regular files to `/sdcard/Download/` and installs APKs with
    /// `adb install -r`. Every argument is passed as an array element, never
    /// through a shell, so spaces and special characters are safe.
    static func transferFiles(urls: [URL], serial: String? = nil) async -> TransferResult {
        guard !urls.isEmpty else {
            return TransferResult(
                succeeded: false,
                message: "No files were dropped.",
                pushedCount: 0,
                installedCount: 0,
                failures: []
            )
        }

        guard let adbPath = resolveBinary("adb") else {
            return TransferResult(
                succeeded: false,
                message: "`adb` was not found. Install it via `brew install scrcpy` (or `brew install android-platform-tools`).",
                pushedCount: 0,
                installedCount: 0,
                failures: []
            )
        }

        let resolvedSerial: String
        switch await resolveDeviceSerial(preferred: serial) {
        case .success(let value):
            resolvedSerial = value
        case .failure(let message):
            return TransferResult(
                succeeded: false,
                message: message,
                pushedCount: 0,
                installedCount: 0,
                failures: []
            )
        }

        let environment = processEnvironment(adbPath: adbPath)
        let fileManager = FileManager.default
        var pushedCount = 0
        var installedCount = 0
        var failures: [TransferFailure] = []

        for url in urls {
            let path = url.path
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: path, isDirectory: &isDirectory) else {
                failures.append(
                    TransferFailure(
                        fileName: url.lastPathComponent,
                        reason: "file not found"
                    )
                )
                continue
            }
            guard !isDirectory.boolValue else {
                failures.append(
                    TransferFailure(
                        fileName: url.lastPathComponent,
                        reason: "folders are not supported — files only"
                    )
                )
                continue
            }

            let isAPK = url.pathExtension.lowercased() == "apk"
            let arguments: [String]
            if isAPK {
                arguments = ["-s", resolvedSerial, "install", "-r", path]
            } else {
                arguments = ["-s", resolvedSerial, "push", path, "/sdcard/Download/"]
            }

            let result = await runCommand(
                executable: adbPath,
                arguments: arguments,
                environment: environment,
                timeout: 60
            )

            if let launchError = result.launchError {
                failures.append(
                    TransferFailure(
                        fileName: url.lastPathComponent,
                        reason: "failed to run adb: \(launchError)"
                    )
                )
                continue
            }
            if result.timedOut {
                failures.append(
                    TransferFailure(
                        fileName: url.lastPathComponent,
                        reason: "timed out after 60 seconds"
                    )
                )
                continue
            }
            guard result.exitCode == 0 else {
                let detail = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
                let reason = detail.isEmpty
                    ? "adb exited with code \(result.exitCode)"
                    : "adb exited with code \(result.exitCode): \(detail)"
                failures.append(
                    TransferFailure(fileName: url.lastPathComponent, reason: reason)
                )
                continue
            }

            if isAPK {
                installedCount += 1
            } else {
                pushedCount += 1
            }
        }

        var parts: [String] = []
        if pushedCount > 0 {
            parts.append("\(pushedCount) file\(pushedCount == 1 ? "" : "s") sent to /sdcard/Download/")
        }
        if installedCount > 0 {
            parts.append("\(installedCount) APK\(installedCount == 1 ? "" : "s") installed")
        }

        var message = parts.isEmpty
            ? "No files were processed."
            : parts.joined(separator: " · ") + "."

        if !failures.isEmpty {
            let details = failures
                .map { "\($0.fileName): \($0.reason)" }
                .joined(separator: "; ")
            message += " \(failures.count) failed — \(details)."
        }

        return TransferResult(
            succeeded: failures.isEmpty && (pushedCount + installedCount) > 0,
            message: message,
            pushedCount: pushedCount,
            installedCount: installedCount,
            failures: failures
        )
    }

    // MARK: Phone file browser (read-only) — listing, recent captures, pull

    /// `~/Downloads/Mirandro`, the destination of "Tarik ke Mac".
    static func phonePullsDirectory() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Downloads", isDirectory: true)
            .appendingPathComponent("Mirandro", isDirectory: true)
    }

    /// Lists one phone directory through toybox `ls -l`. The path is
    /// single-quoted for the remote shell and gets a trailing slash so a
    /// directory symlink (such as /sdcard itself) is followed instead of
    /// being shown as a link. Strictly read-only: nothing on the phone is
    /// modified by the File tab.
    static func listPhoneDirectory(serial: String?, path: String) async -> PhoneListingResult {
        guard let adbPath = resolveBinary("adb") else {
            return .failed(.message("`adb` was not found."))
        }
        let resolvedSerial: String
        switch await resolveDeviceSerial(preferred: serial) {
        case .success(let value):
            resolvedSerial = value
        case .failure(let message):
            return .failed(message == noDeviceMessage ? .noDevice : .message(message))
        }

        return await listPhoneDirectoryContents(
            adbPath: adbPath,
            serial: resolvedSerial,
            directory: normalizedDirectory(path),
            environment: processEnvironment(adbPath: adbPath)
        )
    }

    /// Newest photos and screenshots (by modification time) from
    /// /sdcard/DCIM/Camera and /sdcard/Pictures/Screenshots. A folder that
    /// is missing or unreadable is simply skipped; the failure is reported
    /// only when nothing at all could be read.
    static func recentPhoneCaptures(serial: String?, limit: Int = 5) async -> PhoneRecentItemsResult {
        guard let adbPath = resolveBinary("adb") else {
            return PhoneRecentItemsResult(items: [], failure: .message("`adb` was not found."))
        }
        let resolvedSerial: String
        switch await resolveDeviceSerial(preferred: serial) {
        case .success(let value):
            resolvedSerial = value
        case .failure(let message):
            return PhoneRecentItemsResult(
                items: [],
                failure: message == noDeviceMessage ? .noDevice : .message(message)
            )
        }

        let environment = processEnvironment(adbPath: adbPath)
        var candidates: [(item: PhonePullItem, modified: Date?)] = []
        var firstFailure: PhoneListingFailure?

        for directory in ["/sdcard/DCIM/Camera", "/sdcard/Pictures/Screenshots"] {
            let listing = await listPhoneDirectoryContents(
                adbPath: adbPath,
                serial: resolvedSerial,
                directory: directory,
                environment: environment
            )
            if let failure = listing.failure {
                if firstFailure == nil { firstFailure = failure }
                continue
            }
            for entry in listing.entries where !entry.isDirectory && !entry.isSymlink {
                candidates.append(
                    (
                        PhonePullItem(
                            remotePath: directory + "/" + entry.name,
                            fileName: entry.name,
                            sizeBytes: entry.sizeBytes
                        ),
                        entry.modifiedAt
                    )
                )
            }
        }

        let newest = candidates.sorted { lhs, rhs in
            (lhs.modified ?? .distantPast) > (rhs.modified ?? .distantPast)
        }
        let items = Array(newest.prefix(max(0, limit)))
        return PhoneRecentItemsResult(items: items.map(\.item), failure: items.isEmpty ? firstFailure : nil)
    }

    /// Pulls each item with `adb pull` (folders arrive recursively) into
    /// ~/Downloads/Mirandro, never overwriting: an existing name gains
    /// " (2)", " (3)", … Cancellation through the context terminates the
    /// active adb child (SIGTERM first, SIGKILL after ~2.5 s), and a
    /// partial destination — which never pre-existed — is removed so the
    /// folder stays honest.
    ///
    /// Percentage progress: adb prints no progress without a TTY, so for
    /// single files of known size the growing local file is polled instead;
    /// folders and unknown sizes stay indeterminate until the item lands.
    static func pullPhoneItems(
        serial: String,
        items: [PhonePullItem],
        context: PhonePullContext,
        onProgress: @escaping @Sendable (_ index: Int, _ percent: Int?) -> Void
    ) async -> PhonePullResult {
        guard let adbPath = resolveBinary("adb") else {
            return PhonePullResult(
                pulledCount: 0,
                failedNames: items.map(\.fileName),
                cancelled: false,
                destination: nil,
                message: "`adb` was not found."
            )
        }

        let destination = phonePullsDirectory()
        do {
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        } catch {
            return PhonePullResult(
                pulledCount: 0,
                failedNames: items.map(\.fileName),
                cancelled: false,
                destination: nil,
                message: "Could not create folder \(destination.path): \(error.localizedDescription)"
            )
        }

        let environment = processEnvironment(adbPath: adbPath)
        var pulledCount = 0
        var failedNames: [String] = []

        for (index, item) in items.enumerated() {
            if context.isCancelled { break }
            onProgress(index, nil)

            let destinationURL = uniqueDestinationURL(directory: destination, fileName: item.fileName)

            let process = Process()
            process.executableURL = URL(fileURLWithPath: adbPath)
            // The remote path travels as one argv element straight into
            // adbd's sync service — spaces, quotes and `$` are never
            // re-interpreted by any shell.
            process.arguments = ["-s", serial, "pull", item.remotePath, destinationURL.path]
            process.environment = environment
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice

            let poller: PhonePullProgressPoller?
            if !item.isDirectory, let total = item.sizeBytes, total > 0 {
                poller = PhonePullProgressPoller(
                    path: destinationURL.path,
                    totalBytes: total,
                    index: index,
                    callback: onProgress
                )
            } else {
                poller = nil
            }

            context.setActiveProcess(process)
            poller?.start()
            let outcome = await waitForExit(process, timeout: 1800)
            poller?.stop()
            context.setActiveProcess(nil)

            if context.isCancelled {
                try? FileManager.default.removeItem(at: destinationURL)
                break
            }
            if outcome.timedOut || outcome.launchError != nil || outcome.exitCode != 0 {
                // Anything at a never-before-existing path is a partial
                // write; keep ~/Downloads/Mirandro free of broken files.
                try? FileManager.default.removeItem(at: destinationURL)
                failedNames.append(item.fileName)
                continue
            }

            pulledCount += 1
            onProgress(index, 100)
        }

        return PhonePullResult(
            pulledCount: pulledCount,
            failedNames: failedNames,
            cancelled: context.isCancelled,
            destination: destination,
            message: nil
        )
    }

    // MARK: Phone file browser helpers

    /// Runs `ls -l` on one directory and classifies failures so the UI can
    /// show a calm line ("Tidak dapat diakses") instead of a raw error.
    private static func listPhoneDirectoryContents(
        adbPath: String,
        serial: String,
        directory: String,
        environment: [String: String]
    ) async -> PhoneListingResult {
        let result = await runCommand(
            executable: adbPath,
            arguments: ["-s", serial, "shell", "ls -l \(remoteShellQuoted(directory + "/"))"],
            environment: environment,
            timeout: 10
        )

        if result.timedOut { return .failed(.timeout) }
        if let launchError = result.launchError { return .failed(.message(launchError)) }

        if result.exitCode != 0 {
            let output = result.output
            if output.localizedCaseInsensitiveContains("permission denied")
                || output.localizedCaseInsensitiveContains("no such file or directory") {
                return .failed(.inaccessible)
            }
            let detail = output
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .split(whereSeparator: \.isNewline)
                .last.map(String.init) ?? ""
            return .failed(
                .message(detail.isEmpty ? "ls exited with code \(result.exitCode)." : detail)
            )
        }

        return .success(parseLsLong(result.output))
    }

    /// Strips trailing slashes (keeping a lone "/") so paths join cleanly.
    private static func normalizedDirectory(_ path: String) -> String {
        var normalized = path.trimmingCharacters(in: .whitespacesAndNewlines)
        while normalized.count > 1, normalized.hasSuffix("/") {
            normalized.removeLast()
        }
        return normalized.isEmpty ? "/sdcard" : normalized
    }

    /// Single-quotes a path for the remote shell. Every embedded `'` is
    /// closed, escaped, and reopened, so spaces, quotes and `$` stay inert.
    private static func remoteShellQuoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Parses toybox `ls -l` lines: mode, links, owner, group, size,
    /// "yyyy-MM-dd HH:mm", then the name. Names may contain spaces, so the
    /// name is captured as the raw remainder of the line, and a symlink's
    /// " -> target" suffix is dropped. The "total N" header never matches.
    private static func parseLsLong(_ output: String) -> [PhoneFileEntry] {
        let pattern =
            #"^([\-dlbcps][\-rwxsStT]{9})\s+\d+\s+(\S+)\s+(\S+)\s+(\d+)\s+(\d{4}-\d{2}-\d{2})\s+(\d{2}:\d{2}(?::\d{2})?)\s+(.+)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }

        var entries: [PhoneFileEntry] = []
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine)
            let range = NSRange(line.startIndex..<line.endIndex, in: line)
            guard let match = regex.firstMatch(in: line, range: range) else { continue }

            func group(_ index: Int) -> String? {
                guard let matchRange = Range(match.range(at: index), in: line) else { return nil }
                return String(line[matchRange])
            }

            guard let mode = group(1),
                  let sizeText = group(4),
                  let dateText = group(5),
                  let timeText = group(6),
                  var name = group(7) else { continue }

            let isSymlink = mode.hasPrefix("l")
            if isSymlink, let arrow = name.range(of: " -> ") {
                name = String(name[..<arrow.lowerBound])
            }

            entries.append(
                PhoneFileEntry(
                    name: name,
                    isDirectory: mode.hasPrefix("d"),
                    isSymlink: isSymlink,
                    sizeBytes: Int64(sizeText) ?? 0,
                    modifiedAt: lsDate(dateText: dateText, timeText: timeText)
                )
            )
        }
        return entries
    }

    /// Toybox prints "yyyy-MM-dd HH:mm" (sometimes with seconds). The phone
    /// shows its own local time; parsing in the Mac's zone is the honest
    /// approximation for a same-room companion app.
    private static func lsDate(dateText: String, timeText: String) -> Date? {
        for format in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm"] {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone.current
            formatter.dateFormat = format
            if let date = formatter.date(from: "\(dateText) \(timeText)") {
                return date
            }
        }
        return nil
    }

    /// First free destination name: existing names gain " (2)", " (3)", …
    private static func uniqueDestinationURL(directory: URL, fileName: String) -> URL {
        let fileManager = FileManager.default
        let preferred = directory.appendingPathComponent(fileName)
        guard fileManager.fileExists(atPath: preferred.path) else { return preferred }

        let stem = (fileName as NSString).deletingPathExtension
        let ext = (fileName as NSString).pathExtension
        var counter = 2
        while true {
            let candidate = ext.isEmpty ? "\(stem) (\(counter))" : "\(stem) (\(counter)).\(ext)"
            let url = directory.appendingPathComponent(candidate)
            if !fileManager.fileExists(atPath: url.path) { return url }
            counter += 1
        }
    }

    // MARK: Installed-app actions

    /// Packages whose force-stop, clear-data, and uninstall are always
    /// refused — on the Mac (menu disabled) and again here (command never
    /// leaves). They are the remote link to the phone, whose physical
    /// screen is broken; losing Tailscale means losing remote access.
    static let protectedPackages: Set<String> = ["com.tailscale.ipn"]

    /// Package-name shape check (`^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)+$`)
    /// run before any app command leaves the Mac. A malformed name can
    /// never reach adb, whatever the UI sent.
    static func isValidAppPackageName(_ package: String) -> Bool {
        let pattern = #"^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)+$"#
        return package.range(of: pattern, options: .regularExpression) != nil
    }

    /// `am force-stop <package>`. Needs no confirmation; prints nothing on
    /// success, so success means a clean exit with no error text.
    static func forceStopApp(
        package: String,
        appName: String? = nil,
        serial: String? = nil
    ) async -> ActionResult {
        await guardedAppAction(
            actionLabel: "force-stop",
            command: { ["am", "force-stop", $0] },
            package: package,
            appName: appName,
            serial: serial,
            requiresSuccessWord: false,
            successText: { "Force-stopped \($0)." }
        )
    }

    /// `pm clear <package>` — "Success" is reported only when adb really
    /// answered "Success" (pm exits 0 even on failure).
    static func clearAppData(
        package: String,
        appName: String? = nil,
        serial: String? = nil
    ) async -> ActionResult {
        await guardedAppAction(
            actionLabel: "clear data",
            command: { ["pm", "clear", $0] },
            package: package,
            appName: appName,
            serial: serial,
            requiresSuccessWord: true,
            successText: { "Cleared data for \($0)." }
        )
    }

    /// `pm uninstall <package>` — same honest "Success" requirement.
    static func uninstallApp(
        package: String,
        appName: String? = nil,
        serial: String? = nil
    ) async -> ActionResult {
        await guardedAppAction(
            actionLabel: "uninstall",
            command: { ["pm", "uninstall", $0] },
            package: package,
            appName: appName,
            serial: serial,
            requiresSuccessWord: true,
            successText: { "Uninstalled \($0)." }
        )
    }

    /// Shared path for every app action: validate the package name, refuse
    /// protected packages, resolve the serial, run `adb -s <serial> shell`
    /// with a bounded wait, and classify the output honestly. "Success" is
    /// only claimed when the phone really said so (or, for force-stop, a
    /// clean exit with no error text).
    private static func guardedAppAction(
        actionLabel: String,
        command: (String) -> [String],
        package: String,
        appName: String?,
        serial: String?,
        requiresSuccessWord: Bool,
        successText: (String) -> String
    ) async -> ActionResult {
        guard isValidAppPackageName(package) else {
            return .failure(
                "Invalid package name '\(package)'. \(actionLabel) was not run."
            )
        }
        guard !protectedPackages.contains(package) else {
            return .failure("Protected: required for Tailscale connection.")
        }
        guard let adbPath = resolveBinary("adb") else {
            return .failure("`adb` was not found.")
        }
        let resolvedSerial: String
        switch await resolveDeviceSerial(preferred: serial) {
        case .success(let value):
            resolvedSerial = value
        case .failure(let message):
            return .failure(message)
        }

        let result = await runCommand(
            executable: adbPath,
            arguments: ["-s", resolvedSerial, "shell"] + command(package),
            environment: processEnvironment(adbPath: adbPath),
            timeout: 20
        )

        if let launchError = result.launchError {
            return .failure("Failed to run adb: \(launchError)")
        }
        if result.timedOut {
            return .failure("\(actionLabel) timed out after 20 seconds.")
        }

        let output = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard result.exitCode == 0 else {
            return .failure(
                output.isEmpty
                    ? "\(actionLabel) failed with code \(result.exitCode)."
                    : "Failed: \(output)"
            )
        }
        if requiresSuccessWord {
            guard output.localizedCaseInsensitiveContains("Success") else {
                return .failure(
                    output.isEmpty
                        ? "\(actionLabel) did not return 'Success'."
                        : "Failed: \(output)"
                )
            }
        } else if output.localizedCaseInsensitiveContains("error")
            || output.localizedCaseInsensitiveContains("exception") {
            return .failure("Failed: \(output)")
        }
        return .success(successText(appName ?? package))
    }

    /// Third-party apps only (`pm list packages -3`), with labels resolved
    /// through the same `scrcpy --list-apps` loader the app editor uses;
    /// packages scrcpy does not show keep their package name as the label.
    /// System apps never appear, so they can never be stopped, cleared, or
    /// uninstalled from here.
    static func fetchThirdPartyInstalledApps(serial: String? = nil) async -> AppListResult {
        guard let adbPath = resolveBinary("adb") else {
            return .failure("`adb` was not found.")
        }
        let resolvedSerial: String
        switch await serialForDiscovery(serial) {
        case .success(let value):
            resolvedSerial = value
        case .failure(let message):
            return .failure(message)
        }

        let environment = processEnvironment(adbPath: adbPath)
        let thirdParty = await runCommand(
            executable: adbPath,
            arguments: ["-s", resolvedSerial, "shell", "pm", "list", "packages", "-3"],
            environment: environment,
            timeout: 10
        )
        if thirdParty.launchError != nil || thirdParty.timedOut || thirdParty.exitCode != 0 {
            let detail = thirdParty.output.trimmingCharacters(in: .whitespacesAndNewlines)
            return .failure(
                detail.isEmpty
                    ? "Failed to load third-party app list."
                    : "Failed to load app list: \(detail)"
            )
        }

        let packages = parsePackageList(thirdParty.output)
        guard !packages.isEmpty else {
            return .failure("No third-party apps detected.")
        }

        var labels: [String: String] = [:]
        if let scrcpyPath = resolveBinary("scrcpy") {
            let result = await runCommand(
                executable: scrcpyPath,
                arguments: ["-s", resolvedSerial, "--list-apps"],
                environment: environment,
                timeout: 8
            )
            for app in parseAppList(result.output) {
                labels[app.packageName] = app.name
            }
        }

        let apps = packages
            .map { InstalledApp(name: labels[$0] ?? $0, packageName: $0) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return .success(apps, source: "adb")
    }

    /// `pm list packages` output → bare package names.
    private static func parsePackageList(_ output: String) -> [String] {
        output.split(whereSeparator: \.isNewline).compactMap { rawLine -> String? in
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard line.hasPrefix("package:") else { return nil }
            let package = String(line.dropFirst("package:".count))
            return package.isEmpty ? nil : package
        }
    }

    // MARK: Phone unlock

    /// Reads power and keyguard state before any input is sent. Both Samsung's
    /// KeyguardServiceDelegate.showing and KeyguardStateMonitor.mIsShowing must
    /// be present and agree; an incomplete or transitional dump fails closed.
    static func probePhoneLock(serial: String? = nil) async -> PhoneLockProbeResult {
        guard let adbPath = resolveBinary("adb") else {
            return .failure("`adb` was not found. Could not read lock state.")
        }

        let resolvedSerial: String
        switch await resolveDeviceSerial(preferred: serial) {
        case .success(let value):
            resolvedSerial = value
        case .failure(let message):
            return message == noDeviceMessage ? .noDevice : .failure(message)
        }

        let state = await readPhoneLockState(
            adbPath: adbPath,
            serial: resolvedSerial,
            environment: processEnvironment(adbPath: adbPath)
        )
        switch state {
        case .locked: return .locked(serial: resolvedSerial)
        case .unlocked: return .unlocked
        case .unknown: return .unknown
        }
    }

    /// Runs exactly one PIN attempt. The lock is checked again after waking and
    /// again after the swipe, so a non-secure keyguard can never receive digits.
    static func performPhoneUnlock(serial: String, pin: String) async -> ActionResult {
        guard isValidPhonePIN(pin) else {
            return .failure("Invalid PIN. PIN was not sent.")
        }
        guard let adbPath = resolveBinary("adb") else {
            return .failure("`adb` was not found. PIN was not sent.")
        }

        let environment = processEnvironment(adbPath: adbPath)
        let wake = await runCommand(
            executable: adbPath,
            arguments: ["-s", serial, "shell", "input", "keyevent", "224"],
            environment: environment,
            timeout: 4
        )
        guard wake.exitCode == 0, !wake.timedOut, wake.launchError == nil else {
            return .failure("Could not wake the phone. PIN was not sent.")
        }
        try? await Task.sleep(for: .milliseconds(600))

        switch await readPhoneLockState(adbPath: adbPath, serial: serial, environment: environment) {
        case .unlocked:
            return .success("Phone is already unlocked.")
        case .unknown:
            return .failure("Could not read lock state.")
        case .locked:
            break
        }

        let sizeResult = await runCommand(
            executable: adbPath,
            arguments: ["-s", serial, "shell", "wm", "size"],
            environment: environment,
            timeout: 4
        )
        guard sizeResult.exitCode == 0,
              !sizeResult.timedOut,
              sizeResult.launchError == nil,
              let size = parsePhoneDisplaySize(sizeResult.output) else {
            return .failure("Could not read display size. PIN was not sent.")
        }

        let x = size.width / 2
        let startY = size.height * 82 / 100
        let endY = size.height * 22 / 100
        let swipe = await runCommand(
            executable: adbPath,
            arguments: [
                "-s", serial,
                "shell", "input", "swipe",
                "\(x)", "\(startY)", "\(x)", "\(endY)", "300"
            ],
            environment: environment,
            timeout: 4
        )
        guard swipe.exitCode == 0, !swipe.timedOut, swipe.launchError == nil else {
            return .failure("Could not open the PIN screen. PIN was not sent.")
        }
        try? await Task.sleep(for: .milliseconds(600))

        switch await readPhoneLockState(adbPath: adbPath, serial: serial, environment: environment) {
        case .unlocked:
            return .success("Phone is already unlocked.")
        case .unknown:
            return .failure("Could not read lock state.")
        case .locked:
            break
        }

        // No command name or PIN is placed in argv. adb's standard input feeds
        // a non-interactive Android shell; its output stays in memory only.
        let shellInput = Data("input text \(pin)\nexit\n".utf8)
        let pinResult = await runCapturingBinaryOutput(
            executable: adbPath,
            arguments: ["-s", serial, "shell"],
            environment: environment,
            timeout: 5,
            standardInput: shellInput
        )
        guard pinResult.exitCode == 0,
              !pinResult.timedOut,
              pinResult.launchError == nil else {
            return .failure("Failed to send PIN. No retry attempted.")
        }

        _ = await runCommand(
            executable: adbPath,
            arguments: ["-s", serial, "shell", "input", "keyevent", "66"],
            environment: environment,
            timeout: 4
        )
        try? await Task.sleep(for: .milliseconds(900))

        // Deliberately one post-entry check. Never repeat a possibly wrong PIN.
        switch await readPhoneLockState(adbPath: adbPath, serial: serial, environment: environment) {
        case .unlocked:
            return .success("Phone unlocked.")
        case .locked:
            return .failure("Still locked. Check your saved PIN.")
        case .unknown:
            return .failure("Could not read lock state.")
        }
    }

    private static func readPhoneLockState(
        adbPath: String,
        serial: String,
        environment: [String: String]
    ) async -> PhoneLockState {
        async let powerResult = runCommand(
            executable: adbPath,
            arguments: ["-s", serial, "shell", "dumpsys", "power"],
            environment: environment,
            timeout: 5
        )
        async let policyResult = runCommand(
            executable: adbPath,
            arguments: ["-s", serial, "shell", "dumpsys", "window", "policy"],
            environment: environment,
            timeout: 5
        )

        let power = await powerResult
        let policy = await policyResult
        guard power.exitCode == 0,
              !power.timedOut,
              power.launchError == nil,
              isReadableWakefulness(power.output) else {
            return .unknown
        }

        if policy.exitCode == 0,
           !policy.timedOut,
           policy.launchError == nil,
           let showing = parseKeyguardShowing(policy.output) {
            return showing ? .locked : .unlocked
        }

        // Older Android builds may not expose `dumpsys window policy` as a
        // separate command. The full window dump contains the same policy state.
        let window = await runCommand(
            executable: adbPath,
            arguments: ["-s", serial, "shell", "dumpsys", "window"],
            environment: environment,
            timeout: 5
        )
        guard window.exitCode == 0,
              !window.timedOut,
              window.launchError == nil,
              let showing = parseKeyguardShowing(window.output) else {
            return .unknown
        }
        return showing ? .locked : .unlocked
    }

    private static func isReadableWakefulness(_ output: String) -> Bool {
        guard let wakefulness = firstCapture(
            #"(?m)^\s*mWakefulness=(Awake|Asleep|Dozing|Waking)\s*$"#,
            in: output
        ), !wakefulness.isEmpty,
              let changing = firstCapture(
                #"(?m)^\s*mWakefulnessChanging=(true|false)\s*$"#,
                in: output
              ) else {
            return false
        }
        return wakefulness != "Waking" && changing == "false"
    }

    private static func parseKeyguardShowing(_ output: String) -> Bool? {
        guard let delegateShowing = firstCapture(
            #"(?m)^\s*showing=(true|false)\s*$"#,
            in: output
        ), let monitorShowing = firstCapture(
            #"(?m)^\s*mIsShowing=(true|false)\s*$"#,
            in: output
        ), delegateShowing == monitorShowing else {
            return nil
        }
        return delegateShowing == "true"
    }

    private static func parsePhoneDisplaySize(_ output: String) -> (width: Int, height: Int)? {
        var physical: (width: Int, height: Int)?
        var override: (width: Int, height: Int)?

        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            guard let value = firstCapture(#"(\d{2,5}x\d{2,5})"#, in: line) else {
                continue
            }
            let dimensions = value.split(separator: "x").compactMap { Int($0) }
            guard dimensions.count == 2, dimensions[0] > 0, dimensions[1] > 0 else {
                continue
            }
            let parsed = (width: dimensions[0], height: dimensions[1])
            if line.hasPrefix("Override size:") {
                override = parsed
            } else if line.hasPrefix("Physical size:") {
                physical = parsed
            }
        }
        return override ?? physical
    }

    // MARK: Device keys

    static func sendKeyEvent(
        _ action: DeviceKeyAction,
        serial: String? = nil
    ) async -> ActionResult {
        guard let adbPath = resolveBinary("adb") else {
            return .failure(
                "`adb` was not found. Install it via `brew install scrcpy` (or `brew install android-platform-tools`)."
            )
        }

        let resolvedSerial: String
        switch await resolveDeviceSerial(preferred: serial) {
        case .success(let value):
            resolvedSerial = value
        case .failure(let message):
            return .failure(message)
        }

        let result = await runCommand(
            executable: adbPath,
            arguments: [
                "-s", resolvedSerial,
                "shell", "input", "keyevent", "\(action.keyCode)"
            ],
            environment: processEnvironment(adbPath: adbPath),
            timeout: 4
        )

        if let launchError = result.launchError {
            return .failure("Failed to run adb: \(launchError)")
        }
        if result.timedOut {
            return .failure("\(action.displayName) timed out after 4 seconds.")
        }
        guard result.exitCode == 0 else {
            let detail = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
            if detail.isEmpty {
                return .failure(
                    "\(action.displayName) failed with code \(result.exitCode)."
                )
            }
            return .failure("\(action.displayName) failed: \(detail)")
        }

        return .success("Sent \(action.displayName) to \(resolvedSerial).")
    }

    // MARK: Battery & TCP/IP helpers

    /// Reads battery state from an already-active adb device.
    ///
    /// This never calls `adb connect`: it simply queries `dumpsys battery` for
    /// the supplied serial and returns `nil` when the device is gone or the
    /// output is incomplete.
    static func fetchBatteryInfo(serial: String) async -> BatteryInfo? {
        let trimmedSerial = serial.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSerial.isEmpty,
              let adbPath = resolveBinary("adb") else {
            return nil
        }

        let environment = processEnvironment(adbPath: adbPath)
        let result = await runCommand(
            executable: adbPath,
            arguments: ["-s", trimmedSerial, "shell", "dumpsys", "battery"],
            environment: environment,
            timeout: 4
        )

        guard result.exitCode == 0,
              !result.timedOut,
              result.launchError == nil else {
            return nil
        }

        return parseBatteryInfo(result.output)
    }

    private static func parseBatteryInfo(_ output: String) -> BatteryInfo? {
        var level: Int?
        var rawTemperature: Int?
        var isCharging = false
        var isPowered = false

        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            let parts = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { continue }

            let key = String(parts[0]).trimmingCharacters(in: .whitespaces).lowercased()
            let value = String(parts[1]).trimmingCharacters(in: .whitespaces).lowercased()

            switch key {
            case "level":
                level = Int(value)
            case "temperature":
                rawTemperature = Int(value)
            case "status":
                if Int(value) == 2 {
                    isCharging = true
                }
            case "ac powered", "usb powered", "wireless powered":
                if value == "true" {
                    isCharging = true
                    isPowered = true
                }
            default:
                break
            }
        }

        guard let level,
              let rawTemperature,
              (0...100).contains(level) else {
            return nil
        }

        let temperatureCelsius = Double(rawTemperature) / 10.0
        guard temperatureCelsius > -30.0,
              temperatureCelsius < 100.0 else {
            return nil
        }

        return BatteryInfo(
            level: level,
            temperatureCelsius: temperatureCelsius,
            isCharging: isCharging,
            isPowered: isPowered
        )
    }

    /// Enables `adb tcpip` for one USB device, or for the first active USB
    /// device when `serial` is nil.
    ///
    /// The phone's Wi-Fi IP is only reported in the result; saved Tailscale and
    /// Wi-Fi addresses are never modified here. `adb tcpip` restarts adbd in TCP
    /// mode, so the same USB transport briefly disappears; this waits for it to
    /// be usable again before returning, so callers can keep using `-s`.
    static func enableTcpipMode(port: Int = 5555, serial: String? = nil) async -> TcpipResult {
        guard let adbPath = resolveBinary("adb") else {
            return .failure(
                "`adb` was not found. Install it via `brew install scrcpy` (or `brew install android-platform-tools`)."
            )
        }

        let environment = processEnvironment(adbPath: adbPath)
        let devicesResult = await runCommand(
            executable: adbPath,
            arguments: ["devices", "-l"],
            environment: environment,
            timeout: 5
        )
        let devices = parseDevices(devicesResult.output)

        let requestedSerial = serial?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let usbDevice: AdbDevice
        if !requestedSerial.isEmpty {
            guard let device = devices.first(where: { $0.serial == requestedSerial }) else {
                return .failure(
                    "USB device \(requestedSerial) was not detected. Reconnect the USB cable and try again."
                )
            }
            guard device.isUSB else {
                return .failure(
                    "\(requestedSerial) is not a USB device; TCP/IP must be enabled over USB."
                )
            }
            guard device.state == .device else {
                return .failure(
                    "USB device \(requestedSerial) is not ready (\(device.state.label)). Check the cable and USB debugging authorization."
                )
            }
            usbDevice = device
        } else {
            guard let device = devices.first(where: { $0.isUSB && $0.state == .device }) else {
                return .failure("No USB phone detected. Plug in a USB cable and try again.")
            }
            usbDevice = device
        }

        let wifiIPv4 = await readWiFiIPv4(
            adbPath: adbPath,
            serial: usbDevice.serial,
            environment: environment
        )

        let result = await runCommand(
            executable: adbPath,
            arguments: ["-s", usbDevice.serial, "tcpip", "\(port)"],
            environment: environment,
            timeout: 6
        )

        guard result.exitCode == 0,
              !result.timedOut,
              result.launchError == nil else {
            let detail = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
            var message = "Failed to enable TCP/IP port \(port) on \(usbDevice.serial)."
            if result.timedOut {
                message += " adb command timed out."
            }
            if !detail.isEmpty {
                message += " \(detail)"
            }
            return .failure(message, wifiIPv4: wifiIPv4)
        }

        guard await waitForUSBTransport(
            adbPath: adbPath,
            serial: usbDevice.serial,
            environment: environment,
            timeout: 8
        ) else {
            return .failure(
                "TCP/IP port \(port) was enabled on \(usbDevice.serial), but the USB transport did not return. Unplug and reconnect the USB cable, then try again.",
                wifiIPv4: wifiIPv4
            )
        }

        var message = "TCP/IP port \(port) enabled on \(usbDevice.serial). You can unplug USB and connect wirelessly."
        if let wifiIPv4 {
            message += " Detected Wi-Fi IP (wlan0): \(wifiIPv4)."
        } else {
            message += " Wi-Fi IP (wlan0) was not detected."
        }

        return .success(message: message, wifiIPv4: wifiIPv4)
    }

    /// Waits until `serial` is a ready USB device again after an adbd restart.
    private static func waitForUSBTransport(
        adbPath: String,
        serial: String,
        environment: [String: String],
        timeout: TimeInterval
    ) async -> Bool {
        // adbd needs a moment to tear the old transport down. Polling
        // immediately could otherwise see the stale pre-restart entry.
        try? await Task.sleep(for: .milliseconds(400))
        let deadline = Date().addingTimeInterval(max(1, timeout))

        while Date() < deadline {
            if Task.isCancelled { return false }

            let devices = await listDevices(adbPath: adbPath, environment: environment)
            if devices.contains(where: { $0.serial == serial && $0.isUSB && $0.state == .device }) {
                return true
            }
            try? await Task.sleep(for: .milliseconds(300))
        }
        return false
    }

    /// One bounded `adb connect` attempt to a saved Tailscale address.
    ///
    /// `adb connect` takes the address directly; the readiness check targets it
    /// with `-s`. Callers decide how long to keep retrying (the recovery wizard
    /// allows ~30 s because the Tailscale app on the phone starts after unlock).
    static func connectTailscaleOnce(address: String) async -> ActionResult {
        guard let adbPath = resolveBinary("adb") else {
            return .failure(
                "`adb` was not found. Install it via `brew install scrcpy` (or `brew install android-platform-tools`)."
            )
        }

        let target: String
        do {
            target = try normalizeAddress(address)
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            return .failure(message)
        }

        let environment = processEnvironment(adbPath: adbPath)
        let connect = await runCommand(
            executable: adbPath,
            arguments: ["connect", target],
            environment: environment,
            timeout: 6
        )

        guard connect.exitCode == 0, !connect.timedOut, connect.launchError == nil else {
            var message = "Tailscale could not reach \(target). Make sure Tailscale is running on the phone after unlocking and both devices are on the same tailnet."
            if connect.timedOut {
                message += " `adb connect` timed out."
            } else if let launchError = connect.launchError {
                message += " \(launchError)"
            } else {
                let detail = connect.output.trimmingCharacters(in: .whitespacesAndNewlines)
                if !detail.isEmpty {
                    message += " \(detail)"
                }
            }
            return .failure(message)
        }

        let state = await runCommand(
            executable: adbPath,
            arguments: ["-s", target, "get-state"],
            environment: environment,
            timeout: 4
        )
        let stateText = state.output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard state.exitCode == 0,
              !state.timedOut,
              state.launchError == nil,
              stateText == "device" else {
            let detail = stateText.isEmpty
                ? (state.timedOut ? "State check timed out." : "Device is not ready.")
                : stateText
            return .failure(
                "Connected to \(target), but the phone is not ready (\(detail)). Tailscale on the phone may not be active yet."
            )
        }

        return .success("Phone is reachable over Tailscale.")
    }

    private static func readWiFiIPv4(
        adbPath: String,
        serial: String,
        environment: [String: String]
    ) async -> String? {
        let result = await runCommand(
            executable: adbPath,
            arguments: ["-s", serial, "shell", "ip", "-f", "inet", "addr", "show", "wlan0"],
            environment: environment,
            timeout: 3
        )

        guard result.exitCode == 0,
              !result.timedOut,
              result.launchError == nil else {
            return nil
        }

        return firstIPv4(in: result.output)
    }

    private static func firstIPv4(in output: String) -> String? {
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let tokens = rawLine
                .split(whereSeparator: { $0 == " " || $0 == "\t" })
                .map(String.init)
            guard let inetIndex = tokens.firstIndex(of: "inet") else { continue }

            let addressIndex = tokens.index(after: inetIndex)
            guard addressIndex < tokens.endIndex else { continue }

            let address = tokens[addressIndex]
                .split(separator: "/", maxSplits: 1)
                .first
                .map(String.init) ?? ""
            guard let normalized = try? normalizeAddress(address),
                  let (host, _) = hostAndPort(from: normalized) else {
                continue
            }
            return host
        }
        return nil
    }

    // MARK: USB diagnostics

    private static func usbDiagnostic(from devices: [AdbDevice]) -> String {
        let usbDevices = devices.filter(\.isUSB)
        guard !usbDevices.isEmpty else {
            return "No USB device detected; connect a USB cable and enable USB debugging on your phone."
        }
        if usbDevices.contains(where: { $0.state == .unauthorized }) {
            return "USB device detected but unauthorized; accept the USB debugging prompt on your phone."
        }
        if usbDevices.contains(where: { $0.state == .offline }) {
            return "USB device detected but offline; unplug and reconnect the USB cable."
        }
        return "No ready USB device found; check the cable and USB debugging authorization."
    }

    // MARK: Process execution

    fileprivate struct CommandResult: Sendable {
        let exitCode: Int32
        let output: String
        let timedOut: Bool
        let launchError: String?
    }

    private struct ProcessOutcome: Sendable {
        let exitCode: Int32
        let timedOut: Bool
        let launchError: String?
    }

    private struct BinaryCommandOutcome: Sendable {
        let exitCode: Int32
        let stdout: Data
        let stderr: Data
        let timedOut: Bool
        let launchError: String?
    }

    /// Marks a file descriptor close-on-exec so concurrently spawned background
    /// processes (`scrcpy`, `/usr/bin/script`, `adb nodaemon server`) can never
    /// inherit pipes or temporary log handles belonging to short-lived commands.
    /// Note: `posix_spawn` `dup2(fd, 0/1/2)` clears `FD_CLOEXEC` on the target
    /// stdio descriptor for the intended child while closing the original FD.
    private static func setCloseOnExec(_ fd: Int32) {
        guard fd >= 0 else { return }
        let flags = fcntl(fd, F_GETFD)
        if flags >= 0 {
            _ = fcntl(fd, F_SETFD, flags | FD_CLOEXEC)
        }
    }

    /// Captures raw stdout (binary-safe) with a bounded wait. Both pipes are
    /// drained on background queues as soon as the process starts so a large
    /// PNG can never fill the pipe buffer and deadlock. Uses `terminationHandler`
    /// (registered before `run()`) instead of `waitUntilExit()` to avoid the
    /// macOS `Process.waitUntilExit()` race on fast-exiting commands.
    private static func runCapturingBinaryOutput(
        executable: String,
        arguments: [String],
        environment: [String: String],
        timeout: TimeInterval,
        standardInput: Data? = nil
    ) async -> BinaryCommandOutcome {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.environment = environment
        let stdinPipe = standardInput.map { _ in Pipe() }
        if let stdinPipe {
            setCloseOnExec(stdinPipe.fileHandleForReading.fileDescriptor)
            setCloseOnExec(stdinPipe.fileHandleForWriting.fileDescriptor)
            process.standardInput = stdinPipe
        } else {
            process.standardInput = FileHandle.nullDevice
        }

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        setCloseOnExec(stdoutPipe.fileHandleForReading.fileDescriptor)
        setCloseOnExec(stdoutPipe.fileHandleForWriting.fileDescriptor)
        setCloseOnExec(stderrPipe.fileHandleForReading.fileDescriptor)
        setCloseOnExec(stderrPipe.fileHandleForWriting.fileDescriptor)
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        return await withCheckedContinuation { continuation in
            let collector = BinaryCommandCollector(continuation: continuation)
            let timeoutFlag = TimeoutFlag()
            let readers = DispatchGroup()

            readers.enter()
            DispatchQueue.global(qos: .utility).async {
                let data = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                collector.setStdout(data)
                readers.leave()
            }
            readers.enter()
            DispatchQueue.global(qos: .utility).async {
                let data = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                collector.setStderr(data)
                readers.leave()
            }

            process.terminationHandler = { terminated in
                let status = terminated.terminationStatus
                let timedOut = timeoutFlag.value
                DispatchQueue.global(qos: .utility).async {
                    // Bound pipe draining so a grandchild daemon (e.g., an
                    // auto-spawned adb server) inheriting stdout/stderr can
                    // never hold this command hostage after the child exits.
                    _ = readers.wait(timeout: .now() + 0.5)
                    collector.resume(
                        exitCode: status,
                        timedOut: timedOut,
                        launchError: nil
                    )
                }
            }

            do {
                try process.run()
            } catch {
                try? stdinPipe?.fileHandleForReading.close()
                try? stdinPipe?.fileHandleForWriting.close()
                try? stdoutPipe.fileHandleForWriting.close()
                try? stderrPipe.fileHandleForWriting.close()
                collector.resume(
                    exitCode: -1,
                    timedOut: false,
                    launchError: error.localizedDescription
                )
                return
            }

            // Close the parent's copies of child-side pipe ends immediately so
            // EOF is driven strictly by the child process.
            try? stdinPipe?.fileHandleForReading.close()
            try? stdoutPipe.fileHandleForWriting.close()
            try? stderrPipe.fileHandleForWriting.close()

            if let standardInput, let stdinPipe {
                DispatchQueue.global(qos: .utility).async {
                    do {
                        try stdinPipe.fileHandleForWriting.write(contentsOf: standardInput)
                        try stdinPipe.fileHandleForWriting.close()
                    } catch {
                        try? stdinPipe.fileHandleForWriting.close()
                    }
                }
            }

            let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
            timer.schedule(deadline: .now() + max(0.1, timeout))
            timer.setEventHandler {
                guard !collector.isResumed else { return }
                if process.isRunning {
                    timeoutFlag.mark()
                    process.terminate()

                    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1) {
                        guard !collector.isResumed else { return }
                        if process.isRunning {
                            kill(process.processIdentifier, SIGKILL)
                        }
                        collector.resume(
                            exitCode: -1,
                            timedOut: true,
                            launchError: nil
                        )
                    }
                } else {
                    // Process already exited, yet terminationHandler or pipe
                    // draining has not resumed yet: guarantee unblock.
                    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.5) {
                        guard !collector.isResumed else { return }
                        let status: Int32 = process.isRunning ? -1 : process.terminationStatus
                        collector.resume(
                            exitCode: status,
                            timedOut: timeoutFlag.value,
                            launchError: nil
                        )
                    }
                }
            }
            collector.attachTimer(timer)
            timer.resume()
        }
    }

    private final class BinaryCommandCollector: @unchecked Sendable {
        private let lock = NSLock()
        private var stdout = Data()
        private var stderr = Data()
        private var resumed = false
        private var timer: DispatchSourceTimer?
        private let continuation: CheckedContinuation<BinaryCommandOutcome, Never>

        init(continuation: CheckedContinuation<BinaryCommandOutcome, Never>) {
            self.continuation = continuation
        }

        var isResumed: Bool {
            lock.lock()
            defer { lock.unlock() }
            return resumed
        }

        func attachTimer(_ timer: DispatchSourceTimer) {
            lock.lock()
            if resumed {
                lock.unlock()
                timer.cancel()
                return
            }
            self.timer = timer
            lock.unlock()
        }

        func setStdout(_ data: Data) {
            lock.lock()
            stdout = data
            lock.unlock()
        }

        func setStderr(_ data: Data) {
            lock.lock()
            stderr = data
            lock.unlock()
        }

        func resume(exitCode: Int32, timedOut: Bool, launchError: String?) {
            lock.lock()
            guard !resumed else {
                lock.unlock()
                return
            }
            resumed = true
            let activeTimer = timer
            timer = nil
            let output = stdout
            let errors = stderr
            lock.unlock()

            activeTimer?.cancel()
            continuation.resume(
                returning: BinaryCommandOutcome(
                    exitCode: exitCode,
                    stdout: output,
                    stderr: errors,
                    timedOut: timedOut,
                    launchError: launchError
                )
            )
        }
    }

    /// Runs a short-lived command with a bounded wait. Output is redirected to a
    /// temporary file instead of a Pipe so a verbose daemon can never deadlock
    /// the app.
    fileprivate static func runCommand(
        executable: String,
        arguments: [String],
        environment: [String: String],
        timeout: TimeInterval
    ) async -> CommandResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.environment = environment
        process.standardInput = FileHandle.nullDevice

        let temporaryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("mirandro-command-\(UUID().uuidString).log")

        FileManager.default.createFile(atPath: temporaryURL.path, contents: nil)
        guard let handle = try? FileHandle(forWritingTo: temporaryURL) else {
            return CommandResult(
                exitCode: -1,
                output: "",
                timedOut: false,
                launchError: "Could not create temporary log file."
            )
        }
        setCloseOnExec(handle.fileDescriptor)

        process.standardOutput = handle
        process.standardError = handle

        let outcome = await waitForExit(process, timeout: timeout) {
            try? handle.close()
        }
        try? handle.close()

        let data = (try? Data(contentsOf: temporaryURL)) ?? Data()
        try? FileManager.default.removeItem(at: temporaryURL)

        return CommandResult(
            exitCode: outcome.exitCode,
            output: String(decoding: data, as: UTF8.self),
            timedOut: outcome.timedOut,
            launchError: outcome.launchError
        )
    }

    private static func waitForExit(
        _ process: Process,
        timeout: TimeInterval,
        afterLaunch: (() -> Void)? = nil
    ) async -> ProcessOutcome {
        await withCheckedContinuation { continuation in
            let state = WaitState(continuation: continuation)
            let timeoutFlag = TimeoutFlag()

            // Register terminationHandler BEFORE process.run() so fast-exiting
            // commands (`pgrep`, `ps`, `adb`) can never race with exit and hang
            // `waitUntilExit()`.
            process.terminationHandler = { terminated in
                state.resume(
                    ProcessOutcome(
                        exitCode: terminated.terminationStatus,
                        timedOut: timeoutFlag.value,
                        launchError: nil
                    )
                )
            }

            do {
                try process.run()
            } catch {
                afterLaunch?()
                state.resume(
                    ProcessOutcome(
                        exitCode: -1,
                        timedOut: false,
                        launchError: error.localizedDescription
                    )
                )
                return
            }

            afterLaunch?()

            let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
            timer.schedule(deadline: .now() + max(0.1, timeout))
            timer.setEventHandler {
                guard !state.isResumed else { return }
                if process.isRunning {
                    timeoutFlag.mark()
                    process.terminate()

                    // Commands normally exit promptly on SIGTERM. Guarantee that
                    // the caller is unblocked even if a child ignores the signal.
                    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1) {
                        guard !state.isResumed else { return }
                        if process.isRunning {
                            kill(process.processIdentifier, SIGKILL)
                        }
                        state.resume(
                            ProcessOutcome(exitCode: -1, timedOut: true, launchError: nil)
                        )
                    }
                } else {
                    // Process already exited; if terminationHandler has not
                    // fired yet, guarantee the continuation still resumes.
                    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.25) {
                        guard !state.isResumed else { return }
                        let status: Int32 = process.isRunning ? -1 : process.terminationStatus
                        state.resume(
                            ProcessOutcome(exitCode: status, timedOut: false, launchError: nil)
                        )
                    }
                }
            }
            state.attachTimer(timer)
            timer.resume()
        }
    }

    private final class WaitState: @unchecked Sendable {
        private let lock = NSLock()
        private var resumed = false
        private var timer: DispatchSourceTimer?
        private let continuation: CheckedContinuation<ProcessOutcome, Never>

        init(continuation: CheckedContinuation<ProcessOutcome, Never>) {
            self.continuation = continuation
        }

        var isResumed: Bool {
            lock.lock()
            defer { lock.unlock() }
            return resumed
        }

        func attachTimer(_ timer: DispatchSourceTimer) {
            lock.lock()
            if resumed {
                lock.unlock()
                timer.cancel()
                return
            }
            self.timer = timer
            lock.unlock()
        }

        func resume(_ outcome: ProcessOutcome) {
            lock.lock()
            guard !resumed else {
                lock.unlock()
                return
            }
            resumed = true
            let activeTimer = timer
            timer = nil
            lock.unlock()

            activeTimer?.cancel()
            continuation.resume(returning: outcome)
        }
    }

    private final class TimeoutFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var flagged = false

        var value: Bool {
            lock.lock()
            defer { lock.unlock() }
            return flagged
        }

        func mark() {
            lock.lock()
            flagged = true
            lock.unlock()
        }
    }

    /// Resumes a continuation exactly once, so racing completions (real result
    /// vs. hard-timeout give-up) are always safe.
    private final class OnceContinuation<T: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var resumed = false
        private let continuation: CheckedContinuation<T, Never>

        init(_ continuation: CheckedContinuation<T, Never>) {
            self.continuation = continuation
        }

        func resume(_ value: T) {
            lock.lock()
            guard !resumed else {
                lock.unlock()
                return
            }
            resumed = true
            lock.unlock()
            continuation.resume(returning: value)
        }
    }
}

// MARK: - Phone pull support

/// Shared between the MainActor store and the background pull loop: the
/// store cancels through it, the engine registers its active adb child so
/// "Batalkan" terminates exactly that process — SIGTERM first, SIGKILL only
/// if the child ignores it, the same philosophy as stopping scrcpy.
final class PhonePullContext: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var activeProcess: Process?

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let process = activeProcess
        lock.unlock()
        guard let process, process.isRunning else { return }
        process.terminate()
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2.5) {
            if process.isRunning {
                kill(process.processIdentifier, SIGKILL)
            }
        }
    }

    func setActiveProcess(_ process: Process?) {
        lock.lock()
        activeProcess = process
        lock.unlock()
    }
}

/// Watches the growing local file of a single-file pull and reports the
/// transfer percentage (capped at 99 until adb reports success). adb prints
/// no progress bar without a TTY, so local growth against the known remote
/// size is the honest progress signal.
private final class PhonePullProgressPoller: @unchecked Sendable {
    private let lock = NSLock()
    private var timer: DispatchSourceTimer?
    private let path: String
    private let totalBytes: Int64
    private let index: Int
    private var lastReported = -1
    private let callback: @Sendable (Int, Int?) -> Void

    init(
        path: String,
        totalBytes: Int64,
        index: Int,
        callback: @escaping @Sendable (Int, Int?) -> Void
    ) {
        self.path = path
        self.totalBytes = totalBytes
        self.index = index
        self.callback = callback
    }

    func start() {
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        timer.schedule(deadline: .now() + .milliseconds(400), repeating: .milliseconds(500))
        timer.setEventHandler { [weak self] in self?.poll() }
        timer.resume()
        lock.lock()
        self.timer = timer
        lock.unlock()
    }

    func stop() {
        lock.lock()
        timer?.cancel()
        timer = nil
        lock.unlock()
    }

    private func poll() {
        lock.lock()
        let timerExists = timer != nil
        lock.unlock()
        guard timerExists, totalBytes > 0 else { return }

        let size = ((try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? Int64) ?? 0
        guard size > 0 else { return }
        let percent = min(99, Int((Double(size) / Double(totalBytes)) * 100))
        guard percent != lastReported else { return }
        lastReported = percent
        callback(index, percent)
    }
}

// MARK: - Session metadata storage

private final class SessionMetadataStore: @unchecked Sendable {
    static let shared = SessionMetadataStore()

    private let lock = NSLock()
    private let url = URL(fileURLWithPath: MirandroEngine.pidPath)

    func load() -> SessionMetadata? {
        lock.lock()
        defer { lock.unlock() }

        guard let data = FileManager.default.contents(atPath: url.path) else {
            return nil
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(SessionMetadata.self, from: data)
    }

    func save(_ metadata: SessionMetadata) {
        lock.lock()
        defer { lock.unlock() }

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(metadata) else { return }
        try? data.write(to: url, options: .atomic)
    }

    func clear() {
        lock.lock()
        defer { lock.unlock() }
        try? FileManager.default.removeItem(at: url)
    }
}

// MARK: - Long-lived scrcpy wrapper retention

/// Exit of a `script` wrapper, which mirrors scrcpy's own exit status.
struct ScriptExitRecord: Sendable, Equatable {
    let scriptPID: Int32
    let status: Int32
    let wasSignal: Bool
}

private final class ScrcpyProcessStore: @unchecked Sendable {
    static let shared = ScrcpyProcessStore()

    private let lock = NSLock()
    private var processes: [UUID: Process] = [:]
    /// Rolling window of recent wrapper exits; bounded so a long-running
    /// Mirandro cannot grow it without end.
    private var exitRecords: [ScriptExitRecord] = []
    private static let exitRecordLimit = 16

    func register(id: UUID, process: Process) {
        lock.lock()
        processes[id] = process
        lock.unlock()
    }

    func finish(id: UUID) {
        lock.lock()
        processes.removeValue(forKey: id)
        lock.unlock()
    }

    func recordExit(scriptPID: Int32, status: Int32, wasSignal: Bool) {
        guard scriptPID > 0 else { return }
        lock.lock()
        exitRecords.append(ScriptExitRecord(scriptPID: scriptPID, status: status, wasSignal: wasSignal))
        if exitRecords.count > Self.exitRecordLimit {
            exitRecords.removeFirst(exitRecords.count - Self.exitRecordLimit)
        }
        lock.unlock()
    }

    func exitRecord(forScriptPID pid: Int32) -> ScriptExitRecord? {
        lock.lock()
        defer { lock.unlock() }
        return exitRecords.last { $0.scriptPID == pid }
    }
}

// MARK: - Managed adb server lifecycle

/// Thread-safe holder for Mirandro's child `adb nodaemon server` process so
/// `applicationWillTerminate` can terminate it synchronously without hanging.
private final class ManagedAdbServerBox: @unchecked Sendable {
    static let shared = ManagedAdbServerBox()

    private let lock = NSLock()
    private var process: Process?

    var isRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return process?.isRunning == true
    }

    @discardableResult
    func start(adbPath: String, environment: [String: String], port: UInt16) -> Bool {
        lock.lock()
        if process?.isRunning == true {
            lock.unlock()
            return true
        }

        let child = Process()
        child.executableURL = URL(fileURLWithPath: adbPath)
        child.arguments = port == 5037
            ? ["nodaemon", "server"]
            : ["-P", "\(port)", "nodaemon", "server"]
        child.environment = environment
        child.standardInput = FileHandle.nullDevice
        child.standardOutput = FileHandle.nullDevice
        child.standardError = FileHandle.nullDevice
        child.terminationHandler = { [weak self] terminated in
            self?.clearIfSame(terminated)
        }

        do {
            try child.run()
            process = child
            lock.unlock()
            return true
        } catch {
            lock.unlock()
            return false
        }
    }

    func stopSynchronously() {
        lock.lock()
        let active = process
        process = nil
        lock.unlock()

        guard let active, active.isRunning else { return }
        let pid = active.processIdentifier
        active.terminate()

        // `adb nodaemon server` exits almost immediately on SIGTERM. Keep the
        // wait tightly bounded so app termination never hangs.
        let deadline = Date().addingTimeInterval(0.3)
        while active.isRunning && Date() < deadline {
            usleep(15_000)
        }
        if active.isRunning, pid > 0 {
            kill(pid, SIGKILL)
        }
    }

    private func clearIfSame(_ terminated: Process) {
        lock.lock()
        if process === terminated {
            process = nil
        }
        lock.unlock()
    }
}

/// Serializes managed `adb nodaemon server` startup/takeover so concurrent
/// launches or reconnect ticks can never spawn duplicate servers.
private actor ManagedAdbServerCoordinator {
    static let shared = ManagedAdbServerCoordinator()

    func ensureServer(
        adbPath: String,
        environment: [String: String],
        forceRestart: Bool
    ) async -> Bool {
        let port = MirandroEngine.adbServerPort(from: environment)

        if ManagedAdbServerBox.shared.isRunning {
            if await MirandroEngine.isAdbServerListening(port: port) {
                return true
            }
            let startupDeadline = Date().addingTimeInterval(1.0)
            while ManagedAdbServerBox.shared.isRunning && Date() < startupDeadline {
                try? await Task.sleep(for: .milliseconds(100))
                if await MirandroEngine.isAdbServerListening(port: port) {
                    return true
                }
            }
            ManagedAdbServerBox.shared.stopSynchronously()
        }

        let externalListening = await MirandroEngine.isAdbServerListening(port: port)
        if externalListening {
            guard forceRestart else { return false }

            _ = await MirandroEngine.runCommand(
                executable: adbPath,
                arguments: ["kill-server"],
                environment: environment,
                timeout: 3
            )

            let closeDeadline = Date().addingTimeInterval(1.5)
            var stillListening = await MirandroEngine.isAdbServerListening(port: port)
            while stillListening && Date() < closeDeadline {
                try? await Task.sleep(for: .milliseconds(150))
                stillListening = await MirandroEngine.isAdbServerListening(port: port)
            }
            if stillListening {
                return false
            }
        }

        guard ManagedAdbServerBox.shared.start(
            adbPath: adbPath,
            environment: environment,
            port: port
        ) else {
            return false
        }

        let readyDeadline = Date().addingTimeInterval(3.0)
        while ManagedAdbServerBox.shared.isRunning && Date() < readyDeadline {
            if await MirandroEngine.isAdbServerListening(port: port) {
                return true
            }
            try? await Task.sleep(for: .milliseconds(100))
        }

        if ManagedAdbServerBox.shared.isRunning,
           await MirandroEngine.isAdbServerListening(port: port) {
            return true
        }

        ManagedAdbServerBox.shared.stopSynchronously()
        return false
    }
}
