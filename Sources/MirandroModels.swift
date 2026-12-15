import Foundation

// MARK: - Device discovery

enum AdbTransportType: String, Sendable {
    case tailscale = "Tailscale"
    case wifi = "Wi-Fi"
    case usb = "USB"

    var displayName: String { rawValue }
}

extension AdbDevice {
    var transportType: AdbTransportType {
        if isUSB { return .usb }
        let host = serial.split(separator: ":", maxSplits: 1).first.map(String.init) ?? serial
        let octets = host.split(separator: ".").compactMap { Int($0) }
        if octets.count == 4, octets[0] == 100, (64...127).contains(octets[1]) {
            return .tailscale
        }
        return .wifi
    }

    var displayLabel: String {
        let model = model?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return model.isEmpty ? "\(serial) · \(transportType.displayName)" : "\(model) · \(serial) · \(transportType.displayName)"
    }
}

// MARK: - Camera and app discovery

struct CameraInfo: Identifiable, Equatable, Sendable {
    let id: String
    let details: String

    var displayName: String {
        details.isEmpty ? id : "\(id) · \(details)"
    }
}

struct CameraListResult: Sendable {
    let succeeded: Bool
    let message: String
    let cameras: [CameraInfo]

    static func success(_ cameras: [CameraInfo]) -> CameraListResult {
        CameraListResult(
            succeeded: true,
            message: cameras.isEmpty ? "No cameras detected." : "Loaded \(cameras.count) camera\(cameras.count == 1 ? "" : "s").",
            cameras: cameras
        )
    }

    static func failure(_ message: String) -> CameraListResult {
        CameraListResult(succeeded: false, message: message, cameras: [])
    }
}

struct DisplayInfo: Identifiable, Equatable, Sendable {
    let id: Int
    let size: String?

    var displayName: String {
        if let size, !size.isEmpty {
            return "Display \(id) · \(size)"
        }
        return "Display \(id)"
    }
}

struct DisplayListResult: Sendable {
    let succeeded: Bool
    let message: String
    let displays: [DisplayInfo]

    static func success(_ displays: [DisplayInfo]) -> DisplayListResult {
        DisplayListResult(
            succeeded: true,
            message: displays.isEmpty ? "No displays detected." : "Loaded \(displays.count) display\(displays.count == 1 ? "" : "s").",
            displays: displays
        )
    }

    static func failure(_ message: String) -> DisplayListResult {
        DisplayListResult(succeeded: false, message: message, displays: [])
    }
}

struct InstalledApp: Identifiable, Equatable, Sendable {
    let name: String
    let packageName: String

    var id: String { packageName }
}

struct AppListResult: Sendable {
    let succeeded: Bool
    let message: String
    let apps: [InstalledApp]

    static func success(_ apps: [InstalledApp], source: String) -> AppListResult {
        AppListResult(
            succeeded: true,
            message: "Loaded \(apps.count) app\(apps.count == 1 ? "" : "s") from \(source).",
            apps: apps
        )
    }

    static func failure(_ message: String) -> AppListResult {
        AppListResult(succeeded: false, message: message, apps: [])
    }
}

// MARK: - Phone file browser

/// One row of a phone directory listing, parsed from toybox `ls -l`
/// output (names may contain spaces; symlinks keep their link flag).
struct PhoneFileEntry: Identifiable, Equatable, Sendable {
    let name: String
    let isDirectory: Bool
    let isSymlink: Bool
    let sizeBytes: Int64
    let modifiedAt: Date?

    var id: String { name }
}

/// Why a directory listing (or the recent-photos lookup) came back empty.
enum PhoneListingFailure: Equatable, Sendable {
    case noDevice
    case timeout
    case inaccessible
    case message(String)

    /// Short honest line shown inside the File tab (never an alert).
    var displayMessage: String {
        switch self {
        case .noDevice: return "Phone is not connected."
        case .timeout: return "Request timed out. Try again."
        case .inaccessible: return "Not accessible."
        case .message(let text): return text
        }
    }
}

struct PhoneListingResult: Sendable {
    let entries: [PhoneFileEntry]
    let failure: PhoneListingFailure?

    static func success(_ entries: [PhoneFileEntry]) -> PhoneListingResult {
        PhoneListingResult(entries: entries, failure: nil)
    }

    static func failed(_ failure: PhoneListingFailure) -> PhoneListingResult {
        PhoneListingResult(entries: [], failure: failure)
    }
}

/// One item queued for `adb pull` (folders are pulled recursively).
struct PhonePullItem: Equatable, Sendable {
    /// Absolute path on the phone, passed as a single argv element.
    let remotePath: String
    /// Destination file/folder name under ~/Downloads/Mirandro.
    let fileName: String
    let isDirectory: Bool
    /// Known remote size for single files; used for percentage progress.
    let sizeBytes: Int64?

    init(remotePath: String, fileName: String, isDirectory: Bool = false, sizeBytes: Int64? = nil) {
        self.remotePath = remotePath
        self.fileName = fileName
        self.isDirectory = isDirectory
        self.sizeBytes = sizeBytes
    }
}

struct PhoneRecentItemsResult: Sendable {
    let items: [PhonePullItem]
    let failure: PhoneListingFailure?
}

struct PhonePullResult: Sendable {
    let pulledCount: Int
    let failedNames: [String]
    let cancelled: Bool
    /// Set when the run got far enough to create the destination folder.
    let destination: URL?
    /// Set only for a global failure (adb missing, destination not creatable).
    let message: String?
}

struct AppShortcut: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    var name: String
    var packageName: String
    var displaySpec: String
    var turnScreenOffOverride: Bool?
    /// Optional per-app profile; `nil` (also for data saved before profiles
    /// existed) means "follow the global settings".
    var profile: AppProfile?

    init(
        id: UUID = UUID(),
        name: String,
        packageName: String,
        displaySpec: String = "",
        turnScreenOffOverride: Bool? = nil,
        profile: AppProfile? = nil
    ) {
        self.id = id
        self.name = name
        self.packageName = packageName
        self.displaySpec = displaySpec
        self.turnScreenOffOverride = turnScreenOffOverride
        self.profile = profile
    }
}

// MARK: - Per-app profiles

/// Initial orientation of the (virtual) display, forwarded to scrcpy's
/// `--display-orientation` (values 0/90/180/270, verified in 5.0.1).
/// `auto` emits no flag and lets the device/app decide.
enum DisplayOrientation: String, Codable, CaseIterable, Identifiable, Sendable {
    case auto
    case portrait
    case landscape

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto: return "Auto"
        case .portrait: return "Portrait"
        case .landscape: return "Landscape"
        }
    }

    /// scrcpy argument value; `nil` for "no flag".
    var scrcpyValue: String? {
        switch self {
        case .auto: return nil
        case .portrait: return "0"
        case .landscape: return "90"
        }
    }
}

/// Per-app overlay for the Virtual Display session. Every field is optional
/// so "follow global" stays honest: unset size/DPI fall back to the global
/// Virtual Display values, `qualityPreset == nil` keeps the global quality,
/// and `videoCodec == nil` keeps the global codec.
struct AppProfile: Codable, Equatable, Sendable {
    var width: Int?
    var height: Int?
    var dpi: Int?
    var orientation: DisplayOrientation
    /// `nil` = follow global; `.custom` uses `maxSize`/`bitrateMbps`/`maxFPS`.
    var qualityPreset: SessionConfig.QualityPreset?
    /// Custom max size in pixels; `0` means native resolution.
    var maxSize: Int
    /// Custom bitrate in Mbps.
    var bitrateMbps: Int
    /// Custom max fps.
    var maxFPS: Int
    /// `nil` = follow the global codec setting.
    var videoCodec: SessionConfig.VideoCodec?

    init(
        width: Int? = nil,
        height: Int? = nil,
        dpi: Int? = nil,
        orientation: DisplayOrientation = .auto,
        qualityPreset: SessionConfig.QualityPreset? = nil,
        maxSize: Int = 0,
        bitrateMbps: Int = 8,
        maxFPS: Int = 60,
        videoCodec: SessionConfig.VideoCodec? = nil
    ) {
        self.width = width
        self.height = height
        self.dpi = dpi
        self.orientation = orientation
        self.qualityPreset = qualityPreset
        self.maxSize = maxSize
        self.bitrateMbps = bitrateMbps
        self.maxFPS = maxFPS
        self.videoCodec = videoCodec
    }

    /// Short chip shown on a row, for example "1920×1080 · 60 fps".
    var chipSummary: String {
        var parts: [String] = []
        if let width, let height {
            parts.append("\(width)×\(height)")
        }
        if orientation != .auto {
            parts.append(orientation.displayName.lowercased())
        }
        switch qualityPreset {
        case .none:
            break
        case .some(.custom):
            parts.append("\(maxFPS) fps")
        case .some(let preset):
            parts.append(preset.displayName)
        }
        return parts.joined(separator: " · ")
    }

    /// Lenient decoding: a profile written by an older Mirandro (or hand
    /// edited) keeps working, missing fields fall back to defaults.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        width = try container.decodeIfPresent(Int.self, forKey: .width)
        height = try container.decodeIfPresent(Int.self, forKey: .height)
        dpi = try container.decodeIfPresent(Int.self, forKey: .dpi)
        orientation = try container.decodeIfPresent(DisplayOrientation.self, forKey: .orientation) ?? .auto
        qualityPreset = try container.decodeIfPresent(SessionConfig.QualityPreset.self, forKey: .qualityPreset)
        maxSize = try container.decodeIfPresent(Int.self, forKey: .maxSize) ?? 0
        bitrateMbps = try container.decodeIfPresent(Int.self, forKey: .bitrateMbps) ?? 8
        maxFPS = try container.decodeIfPresent(Int.self, forKey: .maxFPS) ?? 60
        videoCodec = try container.decodeIfPresent(SessionConfig.VideoCodec.self, forKey: .videoCodec)
    }

    /// Returns `config` with this profile overlaid on top. Called last when
    /// launching a saved app, so profile fields always win over both the
    /// global settings and the shortcut's legacy `displaySpec`.
    func applied(to config: SessionConfig) -> SessionConfig {
        var overlaid = config
        if let width { overlaid.virtualDisplayWidth = width }
        if let height { overlaid.virtualDisplayHeight = height }
        if let dpi { overlaid.virtualDisplayDPI = dpi }
        overlaid.displayOrientation = orientation
        switch qualityPreset {
        case nil:
            break
        case .custom:
            overlaid.preset = .custom
            overlaid.maxSize = maxSize > 0 ? maxSize : nil
            overlaid.videoBitRate = "\(max(1, bitrateMbps))M"
            overlaid.maxFPS = max(1, maxFPS)
        case .some(let preset):
            // Non-custom presets reapply their size/bitrate/fps values
            // through the preset's own didSet.
            overlaid.preset = preset
        }
        if let codec = videoCodec {
            overlaid.videoCodec = codec
        }
        return overlaid
    }
}

/// Validation bounds for profile fields (same spirit as the global ones).
enum AppProfileValidation {
    static let widthRange = 320...3840
    static let heightRange = 320...3840
    static let dpiRange = 120...640
    static let bitrateRange = 1...20
    static let fpsRange = 15...120
}

// MARK: - Recording

enum RecordOrientation: String, Codable, Sendable, CaseIterable, Identifiable {
    case auto
    case degrees0 = "0"
    case degrees90 = "90"
    case degrees180 = "180"
    case degrees270 = "270"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto: return "Auto"
        case .degrees0: return "0°"
        case .degrees90: return "90°"
        case .degrees180: return "180°"
        case .degrees270: return "270°"
        }
    }
}
