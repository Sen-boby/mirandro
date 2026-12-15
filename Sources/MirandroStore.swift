import AppKit
import Combine
import Network
import SwiftUI

// MARK: - Adaptive quality suggestion tuning
//
// "Poor connection" is detected over a sliding window of telemetry samples
// (one sample per 1 s tick: skipped-frames flag + adb ping). USB sessions
// never record samples, so they never trigger a suggestion.

/// Samples older than this leave the sliding window.
private let qualitySampleWindowSeconds: TimeInterval = 15
/// Poor connection when skipped frames appear in at least this many samples
/// inside the window.
private let poorSkippedSampleCount = 5
/// Poor connection when the average ping stays above this many milliseconds…
private let poorPingThresholdMilliseconds: Double = 60
/// …for at least this many seconds of ping samples…
private let poorPingSustainSeconds: TimeInterval = 10
/// …and only after this many ping samples exist in the window.
private let poorPingMinimumSamples = 3

/// One step down in quality, offered when the connection is poor.
/// Never applied automatically.
enum QualitySuggestion: Equatable {
    case preset(SessionConfig.QualityPreset)
    case customBitrate(Int)

    var message: String {
        switch self {
        case .preset(let preset):
            return "Connection is struggling. Lower quality to \(preset.displayName)?"
        case .customBitrate(let mbps):
            return "Connection is struggling. Lower bitrate to \(mbps) Mbps?"
        }
    }
}

/// Result of the shared Keychain-backed unlock flow. Both the manual
/// "Buka kunci HP" button and the "Pemulihan" wizard use this so PIN handling
/// exists in exactly one place.
enum PhoneUnlockOutcome: Sendable, Equatable {
    case unlocked(String)
    case pinMissing
    case cancelled
    case failed(String)
}

/// One telemetry sample per tick, kept for `qualitySampleWindowSeconds`.
private struct QualitySample {
    let time: Date
    let hadSkippedFrames: Bool
    let latencyMilliseconds: Double?
}

/// The single owner of Mirandro's mutable state, session actions, and polling.
/// Both the main window and MenuBarExtra observe this same MainActor instance.
@MainActor
final class MirandroStore: ObservableObject {
    // MARK: - Persisted settings

    @Published var connectionModeRaw = UserDefaults.standard.string(forKey: "connectionModeRaw")
        ?? ConnectionMode.wifiIP.rawValue {
        didSet { UserDefaults.standard.set(connectionModeRaw, forKey: "connectionModeRaw") }
    }
    @Published var tailscaleAddress = UserDefaults.standard.string(forKey: "tailscaleAddress")
        ?? MirandroEngine.defaultTailscaleAddress {
        didSet { UserDefaults.standard.set(tailscaleAddress, forKey: "tailscaleAddress") }
    }
    @Published var wifiAddress = UserDefaults.standard.string(forKey: "wifiAddress")
        ?? MirandroEngine.defaultWifiAddress {
        didSet { UserDefaults.standard.set(wifiAddress, forKey: "wifiAddress") }
    }
    @Published var autoFallbackToTailscale = UserDefaults.standard.object(forKey: "autoFallbackToTailscale") as? Bool ?? false {
        didSet { UserDefaults.standard.set(autoFallbackToTailscale, forKey: "autoFallbackToTailscale") }
    }

    @Published var qualityPresetRaw = UserDefaults.standard.string(forKey: "qualityPresetRaw")
        ?? SessionConfig.QualityPreset.balanced.rawValue {
        didSet { UserDefaults.standard.set(qualityPresetRaw, forKey: "qualityPresetRaw") }
    }
    @Published var customMaxSize = UserDefaults.standard.object(forKey: "customMaxSize") as? Int ?? 0 {
        didSet {
            UserDefaults.standard.set(customMaxSize, forKey: "customMaxSize")
            selectCustomIfNeeded()
        }
    }
    @Published var customBitrateMbps = UserDefaults.standard.object(forKey: "customBitrateMbps") as? Int ?? 8 {
        didSet {
            UserDefaults.standard.set(customBitrateMbps, forKey: "customBitrateMbps")
            selectCustomIfNeeded()
        }
    }
    @Published var customMaxFPS = UserDefaults.standard.object(forKey: "customMaxFPS") as? Int ?? 60 {
        didSet {
            UserDefaults.standard.set(customMaxFPS, forKey: "customMaxFPS")
            selectCustomIfNeeded()
        }
    }
    @Published var videoCodecRaw = UserDefaults.standard.string(forKey: "videoCodecRaw")
        ?? SessionConfig.VideoCodec.h264.rawValue {
        didSet { UserDefaults.standard.set(videoCodecRaw, forKey: "videoCodecRaw") }
    }
    /// Video buffering delay, clamped to 0...200 ms; 0 emits no flag.
    @Published var videoBufferMs = UserDefaults.standard.object(forKey: "videoBufferMs") as? Int ?? 0 {
        didSet {
            let clamped = min(200, max(0, videoBufferMs))
            if clamped != videoBufferMs {
                videoBufferMs = clamped
                return
            }
            UserDefaults.standard.set(clamped, forKey: "videoBufferMs")
        }
    }

    @Published var turnScreenOff = UserDefaults.standard.object(forKey: "turnScreenOff") as? Bool ?? true {
        didSet { UserDefaults.standard.set(turnScreenOff, forKey: "turnScreenOff") }
    }
    @Published var stayAwake = UserDefaults.standard.object(forKey: "stayAwake") as? Bool ?? true {
        didSet { UserDefaults.standard.set(stayAwake, forKey: "stayAwake") }
    }
    @Published var audioEnabled = UserDefaults.standard.object(forKey: "audioEnabled") as? Bool ?? true {
        didSet { UserDefaults.standard.set(audioEnabled, forKey: "audioEnabled") }
    }
    @Published var recordFormatRaw = UserDefaults.standard.string(forKey: "recordFormatRaw")
        ?? SessionConfig.RecordFormat.mkv.rawValue {
        didSet { UserDefaults.standard.set(recordFormatRaw, forKey: "recordFormatRaw") }
    }
    @Published var recordOrientationRaw = UserDefaults.standard.string(forKey: "recordOrientationRaw")
        ?? RecordOrientation.auto.rawValue {
        didSet { UserDefaults.standard.set(recordOrientationRaw, forKey: "recordOrientationRaw") }
    }
    @Published var noAudioPlayback = UserDefaults.standard.object(forKey: "noAudioPlayback") as? Bool ?? false {
        didSet { UserDefaults.standard.set(noAudioPlayback, forKey: "noAudioPlayback") }
    }
    @Published var disableMouseHover = UserDefaults.standard.object(forKey: "disableMouseHover") as? Bool ?? false {
        didSet { UserDefaults.standard.set(disableMouseHover, forKey: "disableMouseHover") }
    }
    @Published var preferredSerialOverride = UserDefaults.standard.string(forKey: "preferredSerialOverride") ?? "" {
        didSet { UserDefaults.standard.set(preferredSerialOverride, forKey: "preferredSerialOverride") }
    }
    @Published var clipboardAutosync = UserDefaults.standard.object(forKey: "clipboardAutosync") as? Bool ?? true {
        didSet { UserDefaults.standard.set(clipboardAutosync, forKey: "clipboardAutosync") }
    }

    @Published var globalHotkeysEnabled = UserDefaults.standard.object(forKey: "globalHotkeysEnabled") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(globalHotkeysEnabled, forKey: "globalHotkeysEnabled")
            updateHotkeyRegistration()
        }
    }
    @Published var hotkeyCombos: [HotkeyAction: HotkeyCombo] = MirandroStore.loadHotkeyCombos() {
        didSet {
            for action in HotkeyAction.allCases {
                guard let combo = hotkeyCombos[action],
                      let data = try? JSONEncoder().encode(combo) else { continue }
                UserDefaults.standard.set(data, forKey: action.defaultsKey)
            }
            updateHotkeyRegistration()
        }
    }
    @Published private(set) var hotkeyRegistrationErrors: [HotkeyAction: String] = [:]
    @Published var hotkeyCaptureActive = false {
        didSet { updateHotkeyRegistration() }
    }
    @Published var urlCommandsEnabled = UserDefaults.standard.object(forKey: "urlCommandsEnabled") as? Bool ?? true {
        didSet { UserDefaults.standard.set(urlCommandsEnabled, forKey: "urlCommandsEnabled") }
    }
    @Published private(set) var savedApps: [AppShortcut] = MirandroStore.loadSavedApps()

    @Published var virtualDisplayEnabled = UserDefaults.standard.object(forKey: "virtualDisplayEnabled") as? Bool ?? false {
        didSet { UserDefaults.standard.set(virtualDisplayEnabled, forKey: "virtualDisplayEnabled") }
    }
    @Published var virtualDisplayWidth = UserDefaults.standard.object(forKey: "virtualDisplayWidth") as? Int ?? 1920 {
        didSet { UserDefaults.standard.set(virtualDisplayWidth, forKey: "virtualDisplayWidth") }
    }
    @Published var virtualDisplayHeight = UserDefaults.standard.object(forKey: "virtualDisplayHeight") as? Int ?? 1080 {
        didSet { UserDefaults.standard.set(virtualDisplayHeight, forKey: "virtualDisplayHeight") }
    }
    @Published var virtualDisplayDPI = UserDefaults.standard.object(forKey: "virtualDisplayDPI") as? Int ?? 240 {
        didSet { UserDefaults.standard.set(virtualDisplayDPI, forKey: "virtualDisplayDPI") }
    }

    @Published var hidInputEnabled = UserDefaults.standard.object(forKey: "hidInputEnabled") as? Bool ?? false {
        didSet { UserDefaults.standard.set(hidInputEnabled, forKey: "hidInputEnabled") }
    }
    @Published var cameraModeEnabled = UserDefaults.standard.object(forKey: "cameraModeEnabled") as? Bool ?? false {
        didSet { UserDefaults.standard.set(cameraModeEnabled, forKey: "cameraModeEnabled") }
    }
    @Published var cameraFacingRaw = UserDefaults.standard.string(forKey: "cameraFacingRaw")
        ?? SessionConfig.CameraFacing.back.rawValue {
        didSet { UserDefaults.standard.set(cameraFacingRaw, forKey: "cameraFacingRaw") }
    }
    @Published var cameraId = UserDefaults.standard.string(forKey: "cameraId") ?? "" {
        didSet { UserDefaults.standard.set(cameraId, forKey: "cameraId") }
    }
    @Published var cameraSize = UserDefaults.standard.string(forKey: "cameraSize") ?? "" {
        didSet { UserDefaults.standard.set(cameraSize, forKey: "cameraSize") }
    }
    @Published var cameraFps = UserDefaults.standard.object(forKey: "cameraFps") as? Int ?? 0 {
        didSet { UserDefaults.standard.set(cameraFps, forKey: "cameraFps") }
    }
    @Published var cameraTorch = UserDefaults.standard.object(forKey: "cameraTorch") as? Bool ?? false {
        didSet { UserDefaults.standard.set(cameraTorch, forKey: "cameraTorch") }
    }

    @Published var deviceName = UserDefaults.standard.string(forKey: "deviceName") ?? "Android Device" {
        didSet { UserDefaults.standard.set(deviceName, forKey: "deviceName") }
    }
    @Published var activeSessionConfigJSON = UserDefaults.standard.string(forKey: "activeSessionConfigJSON") ?? "" {
        didSet { UserDefaults.standard.set(activeSessionConfigJSON, forKey: "activeSessionConfigJSON") }
    }

    // MARK: - Session and telemetry state

    @Published var isWorking = false {
        didSet { isWorkingSince = isWorking ? Date() : nil }
    }
    @Published var isConnecting = false
    @Published var hasSession = false
    @Published var liveMode: ConnectionMode = .wifiIP
    @Published var liveViaUSB = false
    @Published var liveAddress = ""
    @Published var liveSerial = ""
    @Published var sessionRecording = false
    @Published var recordOnNextLaunch = false
    @Published var recordStartedAt: Date?
    @Published var activeConfig: SessionConfig?
    @Published var liveSince = Date()
    /// Non-nil while a poor-connection quality suggestion waits for a
    /// decision; cleared by "Abaikan", "Terapkan & restart", and session end.
    @Published private(set) var qualitySuggestion: QualitySuggestion?

    @Published var telemetry = ScrcpyTelemetry()
    @Published var fpsHistory: [Double] = []
    @Published var latency: Double?
    @Published var now = Date()
    @Published var batteryInfo: BatteryInfo?
    @Published var activeLaunchedAppName: String?
    @Published var adbDevices: [AdbDevice] = []
    @Published var isLoadingDevices = false
    @Published var isCleaningOffline = false
    @Published var availableCameras: [CameraInfo] = []
    @Published var availableCameraSizes: [String] = []
    @Published var isFetchingCameras = false
    @Published var installedApps: [InstalledApp] = []
    @Published var isFetchingApps = false
    @Published var availableDisplays: [DisplayInfo] = []
    @Published var isFetchingDisplays = false

    @Published var isEnablingTcpip = false
    @Published var isCapturingScreenshot = false
    @Published var pendingKeyAction: DeviceKeyAction?
    @Published var isTransferring = false
    @Published var isUnlockingPhone = false
    @Published var isShowingPhonePINSheet = false
    @Published var isShowingRecoverySheet = false
    @Published private(set) var hasSavedPhonePIN = false

    @Published var statusNotice: String?
    @Published var statusIsError = false
    @Published var statusIsWarning = false
    @Published var errorTitle = "Error"
    @Published var errorMessage = ""
    @Published var isShowingError = false

    @Published var isMainWindowVisible = true
    @Published private(set) var tailscaleSnapshot: TailscaleSnapshot?
    @Published private(set) var missingDependencies: [String] = MirandroEngine.missingDependencies()

    let tailscaleCLIPath: String? = MirandroEngine.findTailscaleCLI()

    private var sessionToken = UUID()
    private var batteryAlertSent = false
    /// "Cabut charger" reminder: set once the notification fires for the
    /// current charge cycle, re-armed by unplug or by the level dropping
    /// 5 points below the configured limit.
    private var chargeReminderSent = false
    /// Last minute appended to the battery history (one sample per minute).
    private var lastBatterySampleAt = Date.distantPast
    private var statusGeneration = 0
    private var lastURLCommandAt = Date.distantPast
    private lazy var hotkeyManager = CarbonHotkeyManager { [weak self] action in
        self?.performHotkey(action)
    }
    private let monitor = MirandroEngine.makeTelemetryMonitor()
    /// Battery/temperature history recorder (one sample per minute, kept 7
    /// days). Filled by the existing battery probe; it owns no timer of its own.
    let batteryHistory = BatteryHistory()

    /// Sliding window behind the poor-connection suggestion.
    private var qualitySamples: [QualitySample] = []
    /// A suggestion is offered at most once per session; "Abaikan" (or
    /// applying it) silences it until the next session starts.
    private var qualitySuggestionSeenThisSession = false

    // MARK: - Tick timer & probe state (single timer owner)

    /// One DispatchSourceTimer on the main queue owns every tick. The old
    /// sequential `Task` loop is gone: it could die silently in a single
    /// unresumed await after a system wake.
    private var tickTimer: DispatchSourceTimer?
    /// Held while a session is live so App Nap can never throttle ticks.
    private var activityAssertion: NSObjectProtocol?
    private var tickCount = 0
    private var lastTickAt = Date()
    /// PIDs of the live session, kept from metadata/launch results so the
    /// liveness check is a pure local `kill(pid, 0)`.
    private var liveScrcpyPID: Int32 = 0
    private var liveScriptPID: Int32 = 0
    /// Set when `kill(pid, 0)` sees scrcpy gone but the wrapper's exit status
    /// is not recorded yet; classification waits until this deadline.
    private var pendingDropDeadline: Date?
    /// Debug switch: pretend the ping probe never completes and confirm the
    /// tick still detects drops (set MIRANDO_HANG_LATENCY=1 to enable).
    private let simulateHungLatencyProbe =
        ProcessInfo.processInfo.environment["MIRANDO_HANG_LATENCY"] == "1"

    /// In-flight probes. A non-nil value means "running since that date";
    /// every value expires automatically in `tickOnce`, so a wedged probe can
    /// never stall the tick that started it.
    private var latencyInFlightSince: Date?
    private var tailscaleInFlightSince: Date?
    private var telemetryInFlightSince: Date?
    private var batteryInFlightSince: Date?
    private var devicesInFlightSince: Date?
    private var confirmInFlightSince: Date?
    private var reconnectInFlightSince: Date?
    private var isWorkingSince: Date?

    /// Diagnostic heartbeat log at /tmp/mirandro-tick.log.
    private let tickLogger = TickLogger()

    // MARK: - Drop detection & auto-reconnect state

    /// True while the current session end was explicitly requested by the
    /// user ("Hentikan", restart, app shortcut, quit). Any session end without
    /// this flag is treated as an unexpected drop.
    private var stopRequestedByUser = false
    private var reconnectPlan: ReconnectPlan?
    private var reconnectAttemptCount = 0
    /// When the next reconnect attempt is due; driven by the tick, never by
    /// `Task.sleep`.
    private var reconnectNextAttemptAt: Date?
    private var reconnectStatusActive = false

    private var pathMonitor: NWPathMonitor?
    private var wakeObserver: NSObjectProtocol?
    private var terminateObserver: NSObjectProtocol?

    // MARK: - Status file & session history

    private let historyStore = MirandroHistoryStore()
    private var activeHistorySession: SessionStats?
    private var didStartHistoryLifecycle = false
    private var didHandleWillQuit = false
    private var lastStatusSnapshot: MirandroStatusSnapshot?
    private var lastStatusWriteAt = Date.distantPast
    private var lastConnectionFailed = false
    @Published private(set) var historyRevision = 0

    var historyEvents: [HistoryEvent] { historyStore.events }

    /// Backoff seconds before each of the 5 reconnect attempts.
    private static let reconnectBackoff: [TimeInterval] = [2, 4, 8, 16, 30]

    /// An H.265 session that dies within this many seconds of starting is
    /// treated as "the phone cannot encode H.265" when the log agrees.
    private static let h265FailureGraceSeconds: TimeInterval = 8

    /// "Sambung ulang otomatis" (Lanjutan > Umum), default on.
    var autoReconnectEnabled: Bool {
        UserDefaults.standard.object(forKey: "autoReconnectEnabled") as? Bool ?? true
    }

    /// "Notifikasi koneksi terputus" (Lanjutan > Umum), default on.
    var dropNotificationsEnabled: Bool {
        UserDefaults.standard.object(forKey: "dropNotificationsEnabled") as? Bool ?? true
    }

    /// "Saran kualitas otomatis" (Lanjutan > Umum), default on.
    var qualitySuggestionEnabled: Bool {
        UserDefaults.standard.object(forKey: "autoQualitySuggestionEnabled") as? Bool ?? true
    }

    /// "Ingatkan cabut charger" (Lanjutan > Baterai), default on.
    var chargeReminderEnabled: Bool {
        UserDefaults.standard.object(forKey: "chargeReminderEnabled") as? Bool ?? true
    }

    /// "Batas (%)" (Lanjutan > Baterai), 60–100 in steps of 5, default 85.
    var chargeReminderThreshold: Int {
        let raw = UserDefaults.standard.object(forKey: "chargeReminderThreshold") as? Int ?? 85
        return min(100, max(60, raw))
    }

    // MARK: "Opsi scrcpy lainnya" (Lanjutan), all default off / minimal.

    /// "Hanya lihat (tanpa kontrol)", default off.
    var viewOnlyModeEnabled: Bool {
        UserDefaults.standard.object(forKey: "scrcpyViewOnly") as? Bool ?? false
    }

    /// "Jendela selalu di atas", default off.
    var alwaysOnTopEnabled: Bool {
        UserDefaults.standard.object(forKey: "scrcpyAlwaysOnTop") as? Bool ?? false
    }

    /// "Mulai dalam layar penuh", default off.
    var startFullscreenEnabled: Bool {
        UserDefaults.standard.object(forKey: "scrcpyStartFullscreen") as? Bool ?? false
    }

    /// "Cegah screensaver Mac saat mirror", default off.
    var disableScreensaverEnabled: Bool {
        UserDefaults.standard.object(forKey: "scrcpyDisableScreensaver") as? Bool ?? false
    }

    /// "Batas waktu sesi (menit)", 0–1440, 0 = nonaktif.
    var scrcpyTimeLimitMinutes: Int {
        let raw = UserDefaults.standard.object(forKey: "scrcpyTimeLimitMinutes") as? Int ?? 0
        return min(1440, max(0, raw))
    }

    /// "Sumber audio", default "Suara HP (output)".
    var scrcpyAudioSource: SessionConfig.AudioSource {
        let raw = UserDefaults.standard.string(forKey: "scrcpyAudioSourceRaw")
            ?? SessionConfig.AudioSource.output.rawValue
        return SessionConfig.AudioSource(rawValue: raw) ?? .output
    }

    /// "Layar yang dicerminkan"; 0 = Utama (scrcpy's default display).
    var scrcpyDisplayId: Int {
        let raw = UserDefaults.standard.object(forKey: "scrcpyDisplayId") as? Int ?? 0
        return max(0, raw)
    }

    // MARK: - Derived settings

    var mode: ConnectionMode {
        ConnectionMode(rawValue: connectionModeRaw) ?? .wifiIP
    }

    var hasConfiguredTailscaleAddress: Bool {
        !tailscaleAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var effectiveAutoFallbackToTailscale: Bool {
        autoFallbackToTailscale && hasConfiguredTailscaleAddress
    }

    var preset: SessionConfig.QualityPreset {
        SessionConfig.QualityPreset(rawValue: qualityPresetRaw) ?? .balanced
    }

    var recordFormat: SessionConfig.RecordFormat {
        SessionConfig.RecordFormat(rawValue: recordFormatRaw) ?? .mkv
    }

    var recordOrientation: RecordOrientation {
        RecordOrientation(rawValue: recordOrientationRaw) ?? .auto
    }

    /// Direct/Relay is only trustworthy while traffic flows through an active
    /// Tailscale session; nil everywhere else (the UI stays blank).
    var tailscaleIsDirect: Bool? {
        guard hasSession, !liveViaUSB, liveMode == .tailscale else { return nil }
        return tailscaleSnapshot?.isDirect
    }

    /// True when the Tailscale CLI is the app-bundle binary, so "Buka
    /// Tailscale" has something meaningful to open.
    var canOpenTailscaleApp: Bool {
        tailscaleCLIPath == MirandroEngine.tailscaleCLIPaths.first
    }

    var cameraFacing: SessionConfig.CameraFacing {
        SessionConfig.CameraFacing(rawValue: cameraFacingRaw) ?? .back
    }

    var videoCodec: SessionConfig.VideoCodec {
        SessionConfig.VideoCodec(rawValue: videoCodecRaw) ?? .h264
    }

    var activeDevices: [AdbDevice] {
        adbDevices.filter { $0.state == .device }
    }

    var offlineNetworkDevices: [AdbDevice] {
        adbDevices.filter { $0.state == .offline && !$0.isUSB }
    }

    var shouldShowDevicePicker: Bool {
        activeDevices.count > 1 || !offlineNetworkDevices.isEmpty
    }

    var visiblePresets: [SessionConfig.QualityPreset] {
        var presets: [SessionConfig.QualityPreset] = [.saver, .balanced, .sharp]
        if preset == .custom {
            presets.append(.custom)
        }
        return presets
    }

    var presetSummary: String {
        switch preset {
        case .saver:
            return "960 px · 2 Mbps · 30 fps"
        case .balanced:
            return "1080 px · 3 Mbps · 60 fps"
        case .sharp:
            return "1600 px · 6 Mbps · 60 fps"
        case .custom:
            let size = customMaxSize > 0 ? "\(customMaxSize) px" : "Native"
            return "\(size) · \(max(1, customBitrateMbps)) Mbps · \(max(1, customMaxFPS)) fps"
        }
    }

    var menuBarSymbol: String {
        if sessionRecording { return "record.circle.fill" }
        return hasSession ? "play.rectangle.fill" : "rectangle.on.rectangle"
    }

    var recordButtonTitle: String {
        if sessionRecording, let recordStartedAt {
            return "Rec \(formattedDuration(since: recordStartedAt))"
        }
        return recordOnNextLaunch && !hasSession ? "Ready to record" : "Record"
    }

    var primaryButtonTitle: String {
        if isConnecting { return "Connecting…" }
        return hasSession ? "Stop" : "Start Mirror"
    }

    var hasPendingChanges: Bool {
        guard hasSession, let activeConfig else { return false }
        return makeConfig(recording: sessionRecording) != activeConfig
    }

    func makeConfig(recording: Bool) -> SessionConfig {
        var config = SessionConfig(
            preset: preset,
            maxSize: customMaxSize > 0 ? customMaxSize : nil,
            videoBitRate: "\(max(1, customBitrateMbps))M",
            maxFPS: max(1, customMaxFPS),
            videoCodec: videoCodec,
            videoBufferMs: videoBufferMs,
            turnScreenOff: cameraModeEnabled ? false : turnScreenOff,
            stayAwake: stayAwake,
            audioEnabled: audioEnabled,
            clipboardAutosyncEnabled: clipboardAutosync,
            recordEnabled: recording,
            recordFormat: recordFormat,
            recordOrientation: recordOrientation,
            noAudioPlayback: noAudioPlayback,
            disableMouseHover: disableMouseHover,
            noControlMode: viewOnlyModeEnabled,
            alwaysOnTop: alwaysOnTopEnabled,
            startFullscreen: startFullscreenEnabled,
            disableScreensaver: disableScreensaverEnabled,
            timeLimitMinutes: scrcpyTimeLimitMinutes,
            audioSource: scrcpyAudioSource,
            displayId: scrcpyDisplayId,
            virtualDisplayEnabled: cameraModeEnabled ? false : virtualDisplayEnabled,
            virtualDisplayWidth: virtualDisplayWidth,
            virtualDisplayHeight: virtualDisplayHeight,
            virtualDisplayDPI: virtualDisplayDPI,
            hidInputEnabled: hidInputEnabled,
            cameraModeEnabled: cameraModeEnabled,
            cameraFacing: cameraFacing,
            cameraId: cameraId,
            cameraSize: cameraSize,
            cameraFps: cameraFps,
            cameraTorch: cameraTorch,
            preferredSerialOverride: preferredSerialOverride.isEmpty ? nil : preferredSerialOverride,
            printFPS: true
        )

        if preset != .custom {
            config.applyQualityPreset()
        }
        return config
    }

    func formattedDuration(since start: Date) -> String {
        let total = max(0, Int(now.timeIntervalSince(start)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }

    private func selectCustomIfNeeded() {
        guard preset != .custom else { return }
        qualityPresetRaw = SessionConfig.QualityPreset.custom.rawValue
    }

    // MARK: - Global hotkeys

    var hotkeyConflicts: Set<HotkeyAction> {
        let grouped = Dictionary(grouping: HotkeyAction.allCases) { action in
            hotkeyCombos[action] ?? action.defaultCombo
        }
        return Set(grouped.values.filter { $0.count > 1 }.flatMap { $0 })
    }

    func setHotkey(_ combo: HotkeyCombo, for action: HotkeyAction) {
        guard combo.hasModifier else { return }
        hotkeyCombos[action] = combo
    }

    private func updateHotkeyRegistration() {
        guard globalHotkeysEnabled, !hotkeyCaptureActive else {
            hotkeyRegistrationErrors = hotkeyManager.update(combos: [:])
            return
        }
        let conflicts = hotkeyConflicts
        let combos = hotkeyCombos.filter { action, _ in !conflicts.contains(action) }
        hotkeyRegistrationErrors = hotkeyManager.update(combos: combos)
    }

    private func performHotkey(_ action: HotkeyAction) {
        guard globalHotkeysEnabled, !hotkeyCaptureActive else { return }
        Task {
            switch action {
            case .screenshot:
                await screenshot()
            case .record:
                await toggleRecording()
            case .mirror:
                if hasSession {
                    await stopMirror()
                } else {
                    await startMirror()
                }
            }
        }
    }

    private static func loadHotkeyCombos() -> [HotkeyAction: HotkeyCombo] {
        var combos: [HotkeyAction: HotkeyCombo] = [:]
        for action in HotkeyAction.allCases {
            if let data = UserDefaults.standard.data(forKey: action.defaultsKey),
               let saved = try? JSONDecoder().decode(HotkeyCombo.self, from: data),
               saved.hasModifier {
                combos[action] = saved
            } else {
                combos[action] = action.defaultCombo
            }
        }
        return combos
    }

    // MARK: - Restricted mirandro:// commands

    func handleIncomingURL(_ url: URL) {
        guard urlCommandsEnabled, let command = MirandroURLCommand(url: url) else { return }
        if case .open(let package) = command,
           !savedApps.contains(where: { $0.packageName == package }) {
            return
        }

        let now = Date()
        guard now.timeIntervalSince(lastURLCommandAt) >= 1 else {
            showStatus("mirandro:// commands are limited to one per second.", isWarning: true)
            return
        }
        lastURLCommandAt = now

        Task {
            switch command {
            case .start:
                await startMirror()
            case .stop:
                await stopMirror()
            case .screenshot:
                await screenshot()
            case .toggleRecording:
                await toggleRecording()
            case .open(let package):
                await openSavedApp(package: package)
            }
            showStatus("Ran \(command.displayURL).")
        }
    }

    func refreshDependencies() {
        missingDependencies = MirandroEngine.missingDependencies()
    }

    // MARK: - One shared tick timer

    func startPolling() {
        refreshDependencies()
        updateHotkeyRegistration()
        startSystemMonitors()
        if !didStartHistoryLifecycle {
            didStartHistoryLifecycle = true
            historyStore.trimOnLaunch()
            historyRevision &+= 1
            recordHistory(HistoryEvent(type: "app_launch"))
            writeStatusIfNeeded(force: true)
        }
        guard tickTimer == nil else { return }
        startTickTimer()
        Task { [weak self] in
            await self?.refreshSession()
        }
    }

    private func startTickTimer() {
        lastTickAt = Date()
        let bridge = SystemEventBridge(store: self)
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(
            deadline: .now() + .milliseconds(300),
            repeating: .milliseconds(1000),
            leeway: .milliseconds(250)
        )
        timer.setEventHandler { [bridge] in
            MainActor.assumeIsolated {
                bridge.store?.tickOnce()
            }
        }
        timer.resume()
        tickTimer = timer
        tickLogger.append("tick timer started")
    }

    /// Fresh timer after a wake: whatever the old one's state was, this one
    /// is guaranteed to fire again.
    private func restartTickTimer() {
        tickTimer?.cancel()
        tickTimer = nil
        startTickTimer()
    }

    /// One synchronous heartbeat. It never awaits: the pure local liveness
    /// check runs first, and every heavy probe is spawned as a bounded
    /// fire-and-forget task whose in-flight flag expires automatically.
    func tickOnce() {
        let now = Date()
        let gap = now.timeIntervalSince(lastTickAt)
        lastTickAt = now
        tickCount += 1
        self.now = now

        // Safety net for wedged user actions: isWorking blocks verification,
        // so it must never be able to stick forever.
        if isWorking, let since = isWorkingSince, now.timeIntervalSince(since) > 60 {
            tickLogger.append("EXPIRED isWorking age=\(Int(now.timeIntervalSince(since)))s")
            isWorking = false
            isConnecting = false
            isWorkingSince = nil
            Task { [weak self] in
                await self?.refreshSession()
            }
        }

        let verifyOutcome = verifyLivenessLocally()
        classifyPendingExit(now: now)
        driveReconnectSchedule(now: now)

        scheduleLatencyProbe(now: now)
        scheduleTailscaleProbe(now: now)
        scheduleTelemetryPoll(now: now)
        scheduleAsyncConfirmation(now: now)
        scheduleBatteryProbe(now: now)
        scheduleDeviceProbe(now: now)

        recordQualitySample(now: now)
        evaluateQualitySuggestion(now: now)

        if gap > 10, tickCount > 1 {
            // Sleep/wake, App Nap, or a blocked main thread ended here. The
            // verification above already ran; this line marks the gap.
            tickLogger.append("HEARTBEAT-GAP gap=\(Int(gap))s — verification was forced")
        }

        tickLogger.append(
            "tick=\(tickCount) gap=\(String(format: "%.1f", gap))s verify=\(verifyOutcome) flags=\(inFlightSummary())"
        )
        writeStatusIfNeeded(now: now)
    }

    private func inFlightSummary() -> String {
        var parts: [String] = []
        if latencyInFlightSince != nil { parts.append("lat") }
        if tailscaleInFlightSince != nil { parts.append("tailscale") }
        if telemetryInFlightSince != nil { parts.append("tel") }
        if batteryInFlightSince != nil { parts.append("bat") }
        if devicesInFlightSince != nil { parts.append("dev") }
        if confirmInFlightSince != nil { parts.append("confirm") }
        if reconnectInFlightSince != nil { parts.append("reconnect") }
        if isWorking { parts.append("isWorking") }
        return parts.isEmpty ? "-" : parts.joined(separator: ",")
    }

    /// Pure local check: `kill(pid, 0)`, no subprocess, no await. Runs first
    /// in every tick so no probe, timer, or continuation can delay it.
    @discardableResult
    private func verifyLivenessLocally() -> String {
        guard hasSession else { return "idle" }
        guard !isWorking else { return "working" }
        guard liveScrcpyPID > 0 else { return "deferred(no-pid)" }
        guard !MirandroEngine.processIsAlive(liveScrcpyPID) else { return "live:\(liveScrcpyPID)" }

        // scrcpy is gone. Give the `script` wrapper a brief moment to report
        // its exit status, so a window the user closed is never mistaken for
        // a drop.
        if pendingDropDeadline == nil {
            pendingDropDeadline = Date().addingTimeInterval(2)
            tickLogger.append("PID-GONE scrcpy=\(liveScrcpyPID) waiting for wrapper exit status")
        }
        return "dead:\(liveScrcpyPID)"
    }

    /// Classifies an exited session using the wrapper's mirrored exit status:
    /// status 0 means scrcpy ended cleanly (its window was closed by hand)
    /// and counts as a user stop; anything else is a drop. Sessions adopted
    /// from another instance have no recorded status and default to a drop.
    private func classifyPendingExit(now: Date) {
        guard hasSession, !isWorking, let deadline = pendingDropDeadline else { return }

        guard liveScriptPID > 0 else {
            pendingDropDeadline = nil
            declareDrop(reason: "process gone (no script pid)")
            return
        }

        if let record = MirandroEngine.sessionExitStatus(scriptPID: liveScriptPID) {
            pendingDropDeadline = nil
            if record.status == 0, !record.wasSignal {
                let endedByLimit = Self.cleanExitHitTimeLimit(
                    config: activeConfig,
                    since: liveSince,
                    at: now
                )
                tickLogger.append(
                    endedByLimit
                        ? "SESSION-END clean exit status=0 via script wrapper (time limit reached)"
                        : "SESSION-END clean exit status=0 via script wrapper (window closed by user)"
                )
                stopRequestedByUser = true
                showStatus(
                    endedByLimit ? "Session time limit reached." : "Session closed from scrcpy window.",
                    autoClearAfter: 5
                )
                Task { _ = await MirandroEngine.activeSession() }
                clearSessionState(reason: endedByLimit ? "clean exit (time limit)" : "clean exit (window closed)")
            } else {
                declareDrop(
                    reason: record.wasSignal
                        ? "process gone (signal \(record.status))"
                        : "process gone (exit \(record.status))"
                )
            }
            return
        }

        guard now < deadline else {
            pendingDropDeadline = nil
            declareDrop(reason: "process gone (no wrapper status)")
            return
        }
    }

    /// True when a clean (status 0) exit happened approximately at the
    /// configured `--time-limit` deadline, so the status line can say the
    /// session ended by itself instead of claiming a hand-closed window.
    private static func cleanExitHitTimeLimit(
        config: SessionConfig?,
        since: Date,
        at now: Date
    ) -> Bool {
        guard let config, config.timeLimitMinutes > 0 else { return false }
        let deadline = since.addingTimeInterval(TimeInterval(config.timeLimitMinutes * 60))
        return abs(now.timeIntervalSince(deadline)) <= 10
    }

    /// A session ended without a user-requested stop (already classified).
    private func declareDrop(reason: String) {
        guard hasSession, !isWorking else { return }
        if let config = activeConfig,
           Date().timeIntervalSince(liveSince) <= Self.h265FailureGraceSeconds {
            recoverFromH265FailureIfNeeded(config: config)
        }
        clearSessionState(reason: reason)
        Task { _ = await MirandroEngine.activeSession() }
    }

    /// Fallback for phones where H.265 cannot start: when the fresh scrcpy
    /// log shows an encoder/codec error, the codec setting goes back to
    /// H.264 so the next start — including any auto-reconnect plan, which is
    /// built from `activeConfig` — uses H.264 again.
    private func recoverFromH265FailureIfNeeded(config: SessionConfig) {
        guard config.videoCodec == .h265,
              MirandroEngine.logShowsVideoEncoderFailure() else {
            return
        }
        videoCodecRaw = SessionConfig.VideoCodec.h264.rawValue
        activeConfig?.videoCodec = .h264
        showStatus(
            "H.265 failed on this phone. Reverted to H.264.",
            isWarning: true,
            autoClearAfter: 10
        )
        tickLogger.append("H265-FALLBACK codec reverted to h264 after encoder failure")
    }

    // MARK: - Scheduled probes (bounded, expiring, never tick-blocking)

    private func scheduleLatencyProbe(now: Date, force: Bool = false) {
        guard force || tickCount % 2 == 0 else { return }

        if let since = latencyInFlightSince {
            guard now.timeIntervalSince(since) > 4 else { return }
            tickLogger.append("EXPIRED latency-probe age=\(Int(now.timeIntervalSince(since)))s")
            latencyInFlightSince = nil
        }

        guard hasSession, !liveViaUSB else {
            latency = nil
            return
        }

        let address = liveAddress.isEmpty
            ? (liveMode == .tailscale ? tailscaleAddress : wifiAddress)
            : liveAddress
        guard !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            latency = nil
            return
        }

        latencyInFlightSince = now
        let token = sessionToken

        if simulateHungLatencyProbe {
            tickLogger.append("latency probe hung on purpose (MIRANDO_HANG_LATENCY)")
            Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(3600))
                }
                self?.latencyInFlightSince = nil
            }
            return
        }

        Task { [weak self] in
            // Hard-capped inside the engine: a resolver or socket wedged
            // after a system wake can never hold this await hostage.
            let measured = await MirandroEngine.measureTCPLatency(to: address)
            guard let self else { return }
            self.latencyInFlightSince = nil
            guard !Task.isCancelled, token == self.sessionToken, self.hasSession else { return }
            self.latency = measured
            if let measured {
                self.activeHistorySession?.addPing(measured)
            }
        }
    }

    /// Roughly every 5 s during a Tailscale session, roughly every 20 s while
    /// idle and the window is visible.
    private func scheduleTailscaleProbe(now: Date) {
        guard let executable = tailscaleCLIPath else { return }

        let isTailscaleMode = hasSession
            ? (liveMode == .tailscale && !liveViaUSB)
            : mode == .tailscale
        guard isTailscaleMode else { return }

        let trimmedAddress = tailscaleAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedAddress.isEmpty else {
            tailscaleSnapshot = nil
            return
        }

        if hasSession {
            guard tickCount % 5 == 0 else { return }
        } else {
            guard isMainWindowVisible, tickCount % 20 == 0 else { return }
        }

        if let since = tailscaleInFlightSince {
            guard now.timeIntervalSince(since) > 6 else { return }
            tickLogger.append("EXPIRED tailscale-probe age=\(Int(now.timeIntervalSince(since)))s")
            tailscaleInFlightSince = nil
        }

        tailscaleInFlightSince = now
        let address = tailscaleAddress

        Task { [weak self] in
            let data = await MirandroEngine.tailscaleStatusJSON(executable: executable)
            guard let self else { return }
            self.tailscaleInFlightSince = nil
            guard !Task.isCancelled else { return }

            guard let data, let status = TailscaleStatus.decode(data) else {
                // Unknown stays blank; do not keep claiming stale state.
                self.tailscaleSnapshot = nil
                return
            }
            self.tailscaleSnapshot = TailscaleSnapshot.make(from: status, phoneAddress: address)
        }
    }

    private func scheduleTelemetryPoll(now: Date) {
        guard hasSession else { return }

        if let since = telemetryInFlightSince {
            guard now.timeIntervalSince(since) > 3 else { return }
            tickLogger.append("EXPIRED telemetry-poll age=\(Int(now.timeIntervalSince(since)))s")
            telemetryInFlightSince = nil
        }

        telemetryInFlightSince = now
        let token = sessionToken
        let monitor = self.monitor

        Task { [weak self] in
            let snapshot = await Task.detached(priority: .utility) {
                monitor.poll()
            }.value
            guard let self else { return }
            self.telemetryInFlightSince = nil
            guard !Task.isCancelled, token == self.sessionToken, self.hasSession else { return }
            let hadNewContent = snapshot.lastUpdate != self.telemetry.lastUpdate
            self.telemetry = snapshot
            if hadNewContent {
                self.activeHistorySession?.addTelemetry(snapshot)
            }
            self.fpsHistory.append(Double(snapshot.fps ?? 0))
            while self.fpsHistory.count > 28 {
                self.fpsHistory.removeFirst()
            }
        }
    }

    /// Secondary confirmation through the engine (PID identity via `ps`,
    /// stale metadata cleanup) every ~4 s. The primary check is the local
    /// `kill(pid, 0)` above; this one only catches exotic cases such as a
    /// recycled PID.
    private func scheduleAsyncConfirmation(now: Date) {
        guard hasSession, !isWorking else { return }
        guard tickCount % 4 == 0 else { return }

        if let since = confirmInFlightSince {
            guard now.timeIntervalSince(since) > 10 else { return }
            tickLogger.append("EXPIRED confirm-probe age=\(Int(now.timeIntervalSince(since)))s")
            confirmInFlightSince = nil
        }

        confirmInFlightSince = now

        Task { [weak self] in
            let metadata = await MirandroEngine.activeSession()
            guard let self else { return }
            self.confirmInFlightSince = nil
            guard self.hasSession, !self.isWorking, !Task.isCancelled else { return }

            if let metadata {
                if self.liveScrcpyPID == 0 {
                    self.apply(metadata: metadata)
                    self.tickLogger.append("CONFIRM pid=\(metadata.scrcpyPID) adopted from metadata")
                }
            } else {
                self.declareDrop(reason: "engine reports session gone")
            }
        }
    }

    private func scheduleBatteryProbe(now: Date, force: Bool = false) {
        guard force || tickCount % 15 == 0 else { return }
        guard hasSession, !liveSerial.isEmpty else { return }

        if let since = batteryInFlightSince {
            guard now.timeIntervalSince(since) > 12 else { return }
            tickLogger.append("EXPIRED battery-probe age=\(Int(now.timeIntervalSince(since)))s")
            batteryInFlightSince = nil
        }

        batteryInFlightSince = now
        let serial = liveSerial
        let token = sessionToken

        Task { [weak self] in
            let info = await MirandroEngine.fetchBatteryInfo(serial: serial)
            guard let self else { return }
            self.batteryInFlightSince = nil
            guard !Task.isCancelled, token == self.sessionToken,
                  self.hasSession, serial == self.liveSerial else { return }

            self.batteryInfo = info
            guard let info else { return }
            if info.level >= 20 || info.isCharging {
                self.batteryAlertSent = false
            } else if info.level <= 15 && !self.batteryAlertSent {
                self.batteryAlertSent = true
                self.sendLowBatteryNotification(level: info.level)
            }
            self.evaluateChargeReminder(info: info)
            self.recordBatteryHistorySample(info: info, now: Date())
        }
    }

    // MARK: - Charge-limit reminder

    /// Notifies once per charge cycle while the phone stays plugged in at or
    /// above the configured limit. "Powered" comes from the dumpsys powered
    /// flags, so it stays true even while Samsung battery protection reports
    /// "not charging". Re-arms when the phone is unplugged, or when the level
    /// drops 5 points below the limit.
    private func evaluateChargeReminder(info: BatteryInfo) {
        guard chargeReminderEnabled else {
            chargeReminderSent = false
            return
        }
        let threshold = chargeReminderThreshold

        if !info.isPowered {
            chargeReminderSent = false
            return
        }
        if chargeReminderSent {
            if info.level <= threshold - 5 {
                chargeReminderSent = false
            } else {
                return
            }
        }
        if info.level >= threshold {
            chargeReminderSent = true
            sendChargeReminderNotification(level: info.level)
        }
    }

    // MARK: - Battery history

    /// Appends at most one sample per minute to the history, driven by the
    /// existing battery probe. No probe (phone unreachable) means no sample,
    /// which is exactly what the chart draws as a gap.
    private func recordBatteryHistorySample(info: BatteryInfo, now: Date) {
        guard now.timeIntervalSince(lastBatterySampleAt) >= 55 else { return }
        lastBatterySampleAt = now
        batteryHistory.append(
            BatterySample(
                time: now,
                level: info.level,
                temperature: info.temperatureCelsius,
                powered: info.isPowered
            )
        )
    }

    private func scheduleDeviceProbe(now: Date) {
        guard tickCount % 15 == 0 else { return }

        if let since = devicesInFlightSince {
            guard now.timeIntervalSince(since) > 12 else { return }
            tickLogger.append("EXPIRED devices-probe age=\(Int(now.timeIntervalSince(since)))s")
            devicesInFlightSince = nil
            isLoadingDevices = false
        }

        devicesInFlightSince = now

        Task { [weak self] in
            let devices = await MirandroEngine.listAdbDevices()
            guard let self else { return }
            self.devicesInFlightSince = nil
            self.isLoadingDevices = false
            guard !Task.isCancelled else { return }
            self.adbDevices = devices
            self.syncDeviceNameFromActiveDevices(devices)
        }
    }

    private func syncDeviceNameFromActiveDevices(_ devices: [AdbDevice]) {
        guard deviceName == "Android Device" || deviceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }
        if let model = devices.first(where: { $0.state == .device })?.model?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !model.isEmpty {
            deviceName = model
        }
    }

    // MARK: - Adaptive quality suggestion (sliding 15 s window)

    /// One sample per tick. USB sessions keep no samples (ping shows "USB"),
    /// so they never trigger a suggestion.
    private func recordQualitySample(now: Date) {
        guard hasSession, !liveViaUSB else {
            qualitySamples = []
            return
        }
        qualitySamples.append(
            QualitySample(
                time: now,
                hadSkippedFrames: telemetry.skippedFrames > 0,
                latencyMilliseconds: latency
            )
        )
        let cutoff = now.addingTimeInterval(-qualitySampleWindowSeconds)
        while let first = qualitySamples.first, first.time < cutoff {
            qualitySamples.removeFirst()
        }
    }

    /// Poor connection = skipped frames in at least 5 of the last 15
    /// samples, OR an average ping above 60 ms sustained for ~10 s.
    private func connectionIsPoor(now: Date) -> Bool {
        guard !qualitySamples.isEmpty else { return false }

        let skippedCount = qualitySamples.filter(\.hadSkippedFrames).count
        if skippedCount >= poorSkippedSampleCount {
            return true
        }

        let pingCutoff = now.addingTimeInterval(-poorPingSustainSeconds)
        let pings = qualitySamples.compactMap { sample -> Double? in
            guard sample.time >= pingCutoff else { return nil }
            return sample.latencyMilliseconds
        }
        guard pings.count >= poorPingMinimumSamples else { return false }
        let average = pings.reduce(0, +) / Double(pings.count)
        return average > poorPingThresholdMilliseconds
    }

    /// One step down: Tajam -> Seimbang -> Hemat. Kustom lowers the bitrate
    /// by one third (minimum 1 Mbps). Nil when already at the lowest level.
    private func makeQualitySuggestion() -> QualitySuggestion? {
        switch preset {
        case .sharp:
            return .preset(.balanced)
        case .balanced:
            return .preset(.saver)
        case .saver:
            return nil
        case .custom:
            let current = max(1, customBitrateMbps)
            let lowered = max(1, (current * 2) / 3)
            guard lowered < current else { return nil }
            return .customBitrate(lowered)
        }
    }

    /// Offers the suggestion at most once per session. Nothing is ever
    /// applied automatically; the user decides via the strip in "Kontrol".
    private func evaluateQualitySuggestion(now: Date) {
        guard qualitySuggestionEnabled,
              hasSession,
              !liveViaUSB,
              !isWorking,
              !qualitySuggestionSeenThisSession,
              connectionIsPoor(now: now),
              let suggestion = makeQualitySuggestion() else {
            return
        }
        qualitySuggestionSeenThisSession = true
        qualitySuggestion = suggestion
        tickLogger.append("QUALITY-SUGGESTION shown: \(suggestion)")
    }

    /// "Abaikan": hides the strip for the rest of this session.
    func dismissQualitySuggestion() {
        qualitySuggestion = nil
    }

    /// "Terapkan & restart": steps the quality down and restarts through the
    /// existing graceful path (SIGTERM first). The restart is user-initiated
    /// (`stopRequestedByUser`), so auto-reconnect never treats it as a drop.
    /// Recording, if active, stops with the old session.
    func applyQualitySuggestion() async {
        guard let suggestion = qualitySuggestion, hasSession, !isWorking else { return }
        switch suggestion {
        case .preset(let target):
            qualityPresetRaw = target.rawValue
        case .customBitrate(let mbps):
            customBitrateMbps = mbps
        }
        qualitySuggestion = nil
        await restartSession(
            recording: false,
            errorTitle: "Failed to Apply Quality",
            preserveLaunchedApp: activeLaunchedAppName != nil
        )
    }

    /// App Nap must not be able to throttle ticks while a session is live.
    private func updateActivityAssertion() {
        if hasSession, activityAssertion == nil {
            activityAssertion = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiatedAllowingIdleSystemSleep],
                reason: "Mirandro monitoring active scrcpy session"
            )
            tickLogger.append("ACTIVITY begin (App Nap disabled while session is live)")
        } else if !hasSession, let assertion = activityAssertion {
            ProcessInfo.processInfo.endActivity(assertion)
            activityAssertion = nil
            tickLogger.append("ACTIVITY end")
        }
    }

    private func resetProbeFlags() {
        latencyInFlightSince = nil
        tailscaleInFlightSince = nil
        telemetryInFlightSince = nil
        batteryInFlightSince = nil
        devicesInFlightSince = nil
        confirmInFlightSince = nil
        isLoadingDevices = false
    }

    private func sendLowBatteryNotification(level: Int) {
        postNotification("Phone battery is at \(level)%. Plug in a charger soon.")
    }

    private func sendChargeReminderNotification(level: Int) {
        postNotification("Phone battery is at \(level)%. Unplug the charger to protect battery health.")
    }

    /// One fire-and-forget osascript notification, shared by every battery
    /// reminder. Never blocks the main thread.
    private func postNotification(_ message: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = [
            "-e",
            "on run argv\ndisplay notification (item 1 of argv) with title \"Mirandro\"\nend run",
            message
        ]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
    }

    // MARK: - Status file & session history

    private func currentDeviceModel() -> String? {
        let serial = !liveSerial.isEmpty
            ? liveSerial
            : (adbDevices.first(where: { $0.state == .device })?.serial ?? "")
        if !serial.isEmpty,
           let model = adbDevices.first(where: { $0.serial == serial })?.model?
               .trimmingCharacters(in: .whitespacesAndNewlines),
           !model.isEmpty {
            return model
        }
        let configured = deviceName.trimmingCharacters(in: .whitespacesAndNewlines)
        return configured.isEmpty ? nil : configured
    }

    private func makeStatusSnapshot() -> MirandroStatusSnapshot {
        let modeValue: String
        if hasSession {
            modeValue = liveViaUSB ? "USB" : liveMode.rawValue
        } else {
            modeValue = mode.rawValue
        }

        let addressValue: String?
        if hasSession {
            let live = liveAddress.trimmingCharacters(in: .whitespacesAndNewlines)
            addressValue = live.isEmpty ? nil : live
        } else {
            let configured = (mode == .tailscale ? tailscaleAddress : wifiAddress)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            addressValue = configured.isEmpty ? nil : configured
        }

        let serial = liveSerial.trimmingCharacters(in: .whitespacesAndNewlines)
        let connectionState: String
        if isConnecting {
            connectionState = "connecting"
        } else if hasSession {
            connectionState = "live"
        } else if reconnectPlan != nil {
            connectionState = "reconnecting"
        } else if lastConnectionFailed {
            connectionState = "failed"
        } else {
            connectionState = "idle"
        }

        let appName: String? = hasSession
            ? (activeLaunchedAppName ?? activeConfig?.startAppName ?? activeConfig?.startAppPackage)
            : nil
        let pingMs = hasSession ? latency.map { ($0 * 10).rounded() / 10 } : nil
        let pathType: String? = tailscaleIsDirect.map { $0 ? "Direct" : "Relay" }

        return MirandroStatusSnapshot(
            connectionMode: modeValue,
            connectionAddress: addressValue,
            connectionSerial: hasSession && !serial.isEmpty ? serial : nil,
            connectionState: connectionState,
            sessionActive: hasSession,
            sessionStartedAt: hasSession ? liveSince : nil,
            sessionApp: appName,
            sessionRecording: hasSession && sessionRecording,
            sessionFPS: hasSession ? telemetry.fps : nil,
            sessionPingMs: pingMs,
            deviceModel: currentDeviceModel(),
            batteryPercent: batteryInfo?.level,
            temperatureC: batteryInfo?.temperatureCelsius,
            powered: batteryInfo?.isPowered,
            tailscalePathType: pathType
        )
    }

    private func writeStatusIfNeeded(
        now: Date = Date(),
        force: Bool = false,
        appRunning: Bool = true
    ) {
        guard didStartHistoryLifecycle || force else { return }
        let snapshot = makeStatusSnapshot()
        let changed = snapshot != lastStatusSnapshot
        let due = force || changed || now.timeIntervalSince(lastStatusWriteAt) >= 10
        guard due else { return }
        snapshot.write(updatedAt: now, appRunning: appRunning)
        lastStatusSnapshot = snapshot
        lastStatusWriteAt = now
    }

    private func recordHistory(_ event: HistoryEvent) {
        historyStore.append(event)
        historyRevision &+= 1
    }

    private func shortReason(_ message: String, limit: Int = 160) -> String {
        let firstLine = message.split(whereSeparator: \.isNewline).first.map(String.init) ?? message
        let collapsed = firstLine.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        if collapsed.count <= limit { return collapsed }
        return String(collapsed.prefix(limit - 1)) + "…"
    }

    private func recordConnectFailed(_ result: LaunchResult) {
        var event = HistoryEvent(type: "connect_failed")
        event.reason = shortReason(result.message)
        recordHistory(event)
    }

    private func beginHistorySession(
        mode: String,
        address: String?,
        config: SessionConfig,
        startedAt: Date,
        recordFileName: String?,
        reconnectCount: Int
    ) {
        var startEvent = HistoryEvent(type: "session_start")
        startEvent.mode = mode
        startEvent.address = address
        startEvent.preset = config.preset.rawValue
        if config.preset == .custom {
            startEvent.maxSize = config.maxSize
            startEvent.bitrateMbps = Int(SessionStats.bitrateMbps(from: config.videoBitRate).rounded())
            startEvent.maxFPS = config.maxFPS
        }
        startEvent.app = config.startAppPackage
        startEvent.recording = config.recordEnabled
        recordHistory(startEvent)

        let resolvedName: String?
        if config.recordEnabled {
            resolvedName = recordFileName ?? config.resolvedRecordURL().lastPathComponent
        } else {
            resolvedName = nil
        }
        activeHistorySession = SessionStats(
            startedAt: startedAt,
            mode: mode,
            address: address,
            config: config,
            app: config.startAppPackage == nil ? nil : config.startAppName ?? config.startAppPackage,
            recording: config.recordEnabled,
            recordingFileName: resolvedName,
            reconnectCount: reconnectCount
        )
        if let resolvedName {
            var recordingEvent = HistoryEvent(type: "recording_start")
            recordingEvent.file = resolvedName
            recordHistory(recordingEvent)
        }
    }

    private func endHistorySession(reason: String, endedAt: Date = Date()) {
        guard let stats = activeHistorySession else { return }
        activeHistorySession = nil

        if let fileName = stats.recordingFileName, !fileName.isEmpty {
            var recordingEvent = HistoryEvent(type: "recording_stop")
            recordingEvent.file = fileName
            recordHistory(recordingEvent)
        }

        let summary = stats.summary(endReason: reason, endedAt: endedAt)
        var endEvent = HistoryEvent(type: "session_end")
        endEvent.reason = reason
        endEvent.durationSec = summary.durationSec
        endEvent.avgFps = summary.avgFps
        endEvent.avgPingMs = summary.avgPingMs
        endEvent.maxPingMs = summary.maxPingMs
        endEvent.skippedFrames = summary.skippedFrames
        endEvent.reconnectCount = summary.reconnectCount
        endEvent.estimatedMB = summary.estimatedMB
        recordHistory(endEvent)
    }

    func sevenDayHistorySummary() -> String {
        MirandroHistoryAnalytics.sevenDaySummary(events: historyEvents)
    }

    func historySessions() -> [HistorySession] {
        MirandroHistoryAnalytics.sessions(from: historyEvents)
    }

    func clearHistory() {
        historyStore.clear()
        historyRevision &+= 1
        showStatus("History cleared.")
    }

    func exportHistoryMarkdown(range: HistoryExportRange, to url: URL) {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            ?? "unknown"
        let markdown = MirandroHistoryAnalytics.markdown(
            events: historyEvents,
            range: range,
            version: version,
            deviceModel: currentDeviceModel()
        )
        do {
            try markdown.write(to: url, atomically: true, encoding: .utf8)
            showStatus("History exported to \(url.lastPathComponent)")
        } catch {
            showError("Failed to export history: \(error.localizedDescription)", title: "Export Failed")
        }
    }

    // MARK: - Session actions

    func startMirror() async {
        guard !isWorking, !hasSession else { return }
        cancelReconnect()
        isWorking = true
        isConnecting = true
        lastConnectionFailed = false
        writeStatusIfNeeded()

        let requestedMode = mode
        let shouldRecord = recordOnNextLaunch
        let config = makeConfig(recording: shouldRecord)
        resetTelemetryState()

        if requestedMode == .tailscale, tailscaleSnapshot?.peerOnline == false {
            showStatus(
                "Phone appears offline on Tailscale. Trying anyway…",
                isWarning: true,
                autoClearAfter: 6
            )
        }

        let result = await MirandroEngine.launch(
            mode: requestedMode,
            tailscaleAddress: tailscaleAddress,
            wifiAddress: wifiAddress,
            config: config,
            autoFallbackToTailscale: effectiveAutoFallbackToTailscale
        )

        isConnecting = false
        isWorking = false
        let effectiveMode = result.connectedMode ?? requestedMode
        if let normalized = result.normalizedAddress {
            persist(normalized, for: result.succeeded ? effectiveMode : requestedMode)
        }

        guard result.succeeded else {
            lastConnectionFailed = true
            recordConnectFailed(result)
            // scrcpyLaunchFailed means startScrcpy truncated the log, so any
            // encoder error the log shows belongs to this very launch.
            if result.failureReason == .scrcpyLaunchFailed, config.videoCodec == .h265 {
                recoverFromH265FailureIfNeeded(config: config)
            }
            await refreshSession()
            let title = result.failureReason == .localNetworkDenied
                ? "Local Network Permission Required"
                : "Failed to Start Mirror"
            showError(result.message, title: title)
            writeStatusIfNeeded()
            return
        }

        recordOnNextLaunch = false
        liveMode = effectiveMode
        liveViaUSB = result.connectedViaUSB
        liveAddress = result.normalizedAddress ?? ""
        applySuccessfulSession(config: config, result: result)
        if requestedMode == .wifiIP, effectiveMode == .tailscale, !result.connectedViaUSB {
            showStatus(
                "Wi-Fi unavailable; connected via Tailscale.",
                isWarning: true,
                autoClearAfter: 6
            )
        }
        beginHistorySession(
            mode: result.connectedViaUSB ? "USB" : effectiveMode.rawValue,
            address: result.normalizedAddress ?? (liveAddress.isEmpty ? nil : liveAddress),
            config: config,
            startedAt: liveSince,
            recordFileName: result.recordPath.map { URL(fileURLWithPath: $0).lastPathComponent },
            reconnectCount: 0
        )
        writeStatusIfNeeded()
        kickImmediateSessionProbes()
    }

    func stopMirror() async {
        guard !isWorking else { return }
        cancelReconnect()
        isWorking = true
        stopRequestedByUser = true
        await MirandroEngine.stopSession()

        if await MirandroEngine.activeSession() != nil {
            // The stop failed and the session is still live: a later end of
            // this session must be judged honestly again.
            stopRequestedByUser = false
            isWorking = false
            showError(
                "The scrcpy session is still running and could not be stopped. Close the scrcpy window manually and try again.",
                title: "Failed to Stop Session"
            )
            return
        }

        isWorking = false
        clearSessionState()
        writeStatusIfNeeded()
    }

    func toggleRecording() async {
        guard !isWorking else { return }
        guard hasSession else {
            recordOnNextLaunch.toggle()
            showStatus(recordOnNextLaunch ? "Recording will start with mirror" : "Auto-recording cancelled")
            return
        }

        await restartSession(
            recording: !sessionRecording,
            errorTitle: sessionRecording ? "Failed to Stop Recording" : "Failed to Start Recording",
            preserveLaunchedApp: true
        )
    }

    func restartSession(
        recording: Bool,
        errorTitle: String,
        preserveLaunchedApp: Bool = false
    ) async {
        guard hasSession, !isWorking else { return }
        cancelReconnect()
        stopRequestedByUser = true
        isWorking = true
        var config = makeConfig(recording: recording)
        if preserveLaunchedApp, let current = activeConfig, current.startAppPackage != nil {
            config.cameraModeEnabled = false
            config.virtualDisplayEnabled = true
            config.virtualDisplayWidth = current.virtualDisplayWidth
            config.virtualDisplayHeight = current.virtualDisplayHeight
            config.virtualDisplayDPI = current.virtualDisplayDPI
            config.displayOrientation = current.displayOrientation
            config.turnScreenOff = current.turnScreenOff
            config.startAppPackage = current.startAppPackage
            config.startAppName = current.startAppName
        }
        let result = await MirandroEngine.restartSession(config: config)
        isWorking = false

        guard result.succeeded else {
            if await MirandroEngine.activeSession() == nil {
                clearSessionState()
                if result.failureReason == .scrcpyLaunchFailed, config.videoCodec == .h265 {
                    recoverFromH265FailureIfNeeded(config: config)
                }
            } else {
                // The old session survived the failed restart; future ends of
                // it are genuine drops again.
                stopRequestedByUser = false
            }
            showError(result.message, title: errorTitle)
            writeStatusIfNeeded()
            return
        }

        endHistorySession(reason: "user_stop")
        applySuccessfulSession(config: config, result: result)
        if let metadata = await MirandroEngine.activeSession() {
            apply(metadata: metadata)
        } else if recording {
            recordStartedAt = Date()
        }
        beginHistorySession(
            mode: result.connectedViaUSB ? "USB" : liveMode.rawValue,
            address: result.normalizedAddress ?? (liveAddress.isEmpty ? nil : liveAddress),
            config: config,
            startedAt: liveSince,
            recordFileName: result.recordPath.map { URL(fileURLWithPath: $0).lastPathComponent },
            reconnectCount: 0
        )
        writeStatusIfNeeded()
        kickImmediateSessionProbes()
    }

    func enableTcpip() async {
        guard !isEnablingTcpip else { return }
        isEnablingTcpip = true
        let result = await MirandroEngine.enableTcpipMode()
        isEnablingTcpip = false
        if result.succeeded {
            if let wifiIPv4 = result.wifiIPv4,
               wifiAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                wifiAddress = "\(wifiIPv4):5555"
            }
            var event = HistoryEvent(type: "tcpip_enabled")
            event.wifiIPv4 = result.wifiIPv4
            recordHistory(event)
        }
        showError(
            result.message,
            title: result.succeeded ? "TCP/IP 5555 Enabled" : "Failed to Enable TCP/IP"
        )
    }

    /// Opening "Pemulihan" is an explicit takeover of connection recovery.
    /// Stop automatic retries so they cannot launch scrcpy behind the wizard.
    func beginRecoveryWizard() {
        cancelReconnect()
    }

    private func applySuccessfulSession(config: SessionConfig, result: LaunchResult) {
        resetTelemetryState()
        stopRequestedByUser = false
        lastConnectionFailed = false
        hasSession = true
        liveSerial = result.connectedSerial ?? liveSerial
        liveScrcpyPID = result.scrcpyPID ?? liveScrcpyPID
        liveScriptPID = result.scriptPID ?? liveScriptPID
        pendingDropDeadline = nil
        sessionRecording = config.recordEnabled
        recordStartedAt = config.recordEnabled ? Date() : nil
        activeLaunchedAppName = config.startAppPackage == nil ? nil : config.startAppName ?? config.startAppPackage
        sessionToken = UUID()
        liveSince = Date()
        persistActiveConfig(config)
        updateActivityAssertion()
    }

    /// Triggers one non-blocking round of the existing telemetry, ping, and
    /// battery probes immediately after a session goes live so FPS/PING appear
    /// right away instead of waiting for the next modulo tick.
    private func kickImmediateSessionProbes() {
        let now = Date()
        scheduleTelemetryPoll(now: now)
        scheduleLatencyProbe(now: now, force: true)
        scheduleBatteryProbe(now: now, force: true)
    }

    private func apply(metadata: SessionMetadata) {
        hasSession = true
        liveMode = ConnectionMode(rawValue: metadata.mode) ?? liveMode
        liveViaUSB = metadata.viaUSB
        liveAddress = metadata.address ?? metadata.serial
        liveSerial = metadata.serial
        liveScrcpyPID = metadata.scrcpyPID
        liveScriptPID = metadata.scriptPID
        sessionRecording = metadata.isRecording
        recordStartedAt = metadata.isRecording ? metadata.launchedAt : nil
        activeLaunchedAppName = metadata.launchedAppName
        updateActivityAssertion()
    }

    private func refreshSession() async {
        guard !isWorking else { return }
        if let metadata = await MirandroEngine.activeSession() {
            let wasInactive = !hasSession
            apply(metadata: metadata)
            if wasInactive {
                liveSince = metadata.launchedAt
            }
            if activeConfig == nil {
                activeConfig = decodeActiveConfig()
            }
            if wasInactive, activeHistorySession == nil {
                lastConnectionFailed = false
                let config = activeConfig ?? makeConfig(recording: metadata.isRecording)
                let modeLabel = metadata.viaUSB
                    ? "USB"
                    : (ConnectionMode(rawValue: metadata.mode) ?? .wifiIP).rawValue
                beginHistorySession(
                    mode: modeLabel,
                    address: metadata.address ?? metadata.serial,
                    config: config,
                    startedAt: metadata.launchedAt,
                    recordFileName: metadata.isRecording
                        ? metadata.recordPath.map { URL(fileURLWithPath: $0).lastPathComponent }
                        : nil,
                    reconnectCount: 0
                )
            }
            writeStatusIfNeeded()
        } else {
            clearSessionState()
        }
    }

    private func clearSessionState(reason: String? = nil) {
        let sessionWasLive = hasSession
        let endWasRequested = stopRequestedByUser
        stopRequestedByUser = false

        // Snapshot the connection that must be restored before the live
        // fields are wiped. Without a user-requested stop this is a drop.
        var dropPlan: ReconnectPlan?
        if sessionWasLive, !endWasRequested {
            dropPlan = makeReconnectPlan()
        }
        if sessionWasLive {
            tickLogger.append(
                "SESSION-END expected=\(endWasRequested) reason=\(reason ?? (endWasRequested ? "user stop" : "unexpected"))"
            )
            let historyReason: String
            if reason == "clean exit (time limit)" {
                historyReason = "time_limit"
            } else if endWasRequested {
                historyReason = "user_stop"
            } else {
                historyReason = "drop"
            }
            if !endWasRequested {
                var dropEvent = HistoryEvent(type: "drop_detected")
                dropEvent.reason = reason ?? "unexpected"
                recordHistory(dropEvent)
            }
            endHistorySession(reason: historyReason)
        }

        hasSession = false
        sessionRecording = false
        recordStartedAt = nil
        activeConfig = nil
        activeSessionConfigJSON = ""
        liveSerial = ""
        liveAddress = ""
        liveScrcpyPID = 0
        liveScriptPID = 0
        pendingDropDeadline = nil
        activeLaunchedAppName = nil
        batteryInfo = nil
        batteryAlertSent = false
        sessionToken = UUID()
        resetProbeFlags()
        resetTelemetryState()
        updateActivityAssertion()

        if let dropPlan {
            handleDrop(plan: dropPlan)
        }
        writeStatusIfNeeded()
    }

    private func resetTelemetryState() {
        monitor.reset()
        telemetry = ScrcpyTelemetry()
        fpsHistory = []
        latency = nil
        now = Date()
        qualitySamples = []
        qualitySuggestion = nil
        qualitySuggestionSeenThisSession = false
    }

    private func persist(_ address: String, for mode: ConnectionMode) {
        switch mode {
        case .tailscale:
            tailscaleAddress = address
        case .wifiIP:
            wifiAddress = address
        }
    }

    private func persistActiveConfig(_ config: SessionConfig) {
        activeConfig = config
        if let data = try? JSONEncoder().encode(config),
           let text = String(data: data, encoding: .utf8) {
            activeSessionConfigJSON = text
        } else {
            activeSessionConfigJSON = ""
        }
    }

    private func decodeActiveConfig() -> SessionConfig? {
        guard let data = activeSessionConfigJSON.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(SessionConfig.self, from: data)
    }

    // MARK: - Discovery, app shortcuts, and diagnostics

    func refreshDevices() async {
        guard !isLoadingDevices else { return }
        isLoadingDevices = true
        let devices = await MirandroEngine.listAdbDevices()
        adbDevices = devices
        syncDeviceNameFromActiveDevices(devices)
        isLoadingDevices = false
    }

    func cleanupOfflineDevices() async {
        guard !isCleaningOffline else { return }
        isCleaningOffline = true
        let result = await MirandroEngine.cleanupOfflineDevices()
        await refreshDevices()
        isCleaningOffline = false
        showStatus(result.message, isError: !result.succeeded)
    }

    func loadCameraOptions() async {
        guard !isFetchingCameras else { return }
        isFetchingCameras = true
        let serial = liveSerial.isEmpty ? nil : liveSerial
        let result = await MirandroEngine.fetchCameras(serial: serial)
        availableCameras = result.cameras
        availableCameraSizes = result.succeeded
            ? await MirandroEngine.fetchCameraSizes(serial: serial)
            : []
        isFetchingCameras = false
        showStatus(result.message, isError: !result.succeeded)
    }

    func loadDisplays() async {
        guard !isFetchingDisplays else { return }
        isFetchingDisplays = true
        let serial = liveSerial.isEmpty ? nil : liveSerial
        let result = await MirandroEngine.fetchDisplays(serial: serial)
        availableDisplays = result.displays
        isFetchingDisplays = false
        showStatus(result.message, isError: !result.succeeded)
    }

    /// Loads third-party apps only (`pm list packages -3`), with labels
    /// from the same scrcpy loader the editor uses. The app manager and
    /// the editor's "Muat dari HP" share this one list.
    func loadInstalledApps(quiet: Bool = false) async {
        guard !isFetchingApps else { return }
        isFetchingApps = true
        let serial = liveSerial.isEmpty ? nil : liveSerial
        let result = await MirandroEngine.fetchThirdPartyInstalledApps(serial: serial)
        installedApps = result.apps
        isFetchingApps = false
        if !quiet {
            showStatus(result.message, isError: !result.succeeded)
        }
    }

    // MARK: Installed-app actions ("Aplikasi terpasang")

    @Published var isPerformingAppAction = false

    /// Mirandro never stops, clears, or uninstalls these: they are the
    /// remote link to the phone, whose physical screen is broken.
    func isProtectedAppPackage(_ package: String) -> Bool {
        MirandroEngine.protectedPackages.contains(
            package.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    func forceStopInstalledApp(_ app: InstalledApp) async {
        await runInstalledAppAction(.forceStop, app: app)
    }

    func clearInstalledAppData(_ app: InstalledApp) async {
        await runInstalledAppAction(.clearData, app: app)
    }

    func uninstallInstalledApp(_ app: InstalledApp) async {
        await runInstalledAppAction(.uninstall, app: app)
    }

    private enum InstalledAppActionKind {
        case forceStop
        case clearData
        case uninstall
    }

    /// One guarded path for every phone-side app action: protected
    /// packages are refused here (the engine refuses them again), the
    /// package shape is validated in the engine before any adb command,
    /// and the honest result — "Berhasil" only when the phone said
    /// "Success" — lands in the status line.
    private func runInstalledAppAction(_ kind: InstalledAppActionKind, app: InstalledApp) async {
        guard !isPerformingAppAction else { return }
        let package = app.packageName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isProtectedAppPackage(package) else {
            showStatus("Protected: required for Tailscale connection.", isWarning: true)
            return
        }

        isPerformingAppAction = true
        let serial = activePhoneSerial
        let result: ActionResult
        switch kind {
        case .forceStop:
            showStatus("Force-stopping \(app.name)…", autoClearAfter: nil)
            result = await MirandroEngine.forceStopApp(package: package, appName: app.name, serial: serial)
        case .clearData:
            showStatus("Clearing data for \(app.name)…", autoClearAfter: nil)
            result = await MirandroEngine.clearAppData(package: package, appName: app.name, serial: serial)
        case .uninstall:
            showStatus("Uninstalling \(app.name)…", autoClearAfter: nil)
            result = await MirandroEngine.uninstallApp(package: package, appName: app.name, serial: serial)
        }
        isPerformingAppAction = false

        showStatus(result.message, isError: !result.succeeded)

        // An uninstalled app disappears from the list; refresh quietly so
        // the success line above is not overwritten.
        if case .uninstall = kind, result.succeeded {
            await loadInstalledApps(quiet: true)
        }
    }

    func saveSavedApp(_ shortcut: AppShortcut) {
        if let index = savedApps.firstIndex(where: { $0.id == shortcut.id }) {
            savedApps[index] = shortcut
        } else {
            savedApps.append(shortcut)
        }
        persistSavedApps()
    }

    func deleteSavedApp(id: UUID) {
        savedApps.removeAll { $0.id == id }
        persistSavedApps()
    }

    private func persistSavedApps() {
        guard let data = try? JSONEncoder().encode(savedApps) else { return }
        UserDefaults.standard.set(data, forKey: "appShortcutsJSON")
    }

    private static func loadSavedApps() -> [AppShortcut] {
        guard let data = UserDefaults.standard.data(forKey: "appShortcutsJSON") else { return [] }
        return (try? JSONDecoder().decode([AppShortcut].self, from: data)) ?? []
    }

    func openSavedApp(package: String, shortcutID: UUID? = nil) async {
        let shortcut = savedApps.first { candidate in
            candidate.packageName == package
                && (shortcutID == nil || candidate.id == shortcutID)
        }
        guard let shortcut else {
            showStatus("App is not in the saved list.", isWarning: true)
            return
        }
        await launchSavedApp(shortcut)
    }

    private func launchSavedApp(_ shortcut: AppShortcut) async {
        guard !isWorking else { return }
        let package = shortcut.packageName.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = shortcut.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !package.isEmpty else {
            showError("App package name is empty.", title: "Incomplete App")
            return
        }

        let normalizedSpec = shortcut.displaySpec
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "×", with: "x")
        var dimensions: (width: Int, height: Int, dpi: Int?)?
        if !normalizedSpec.isEmpty {
            guard let parsed = Self.parseDisplaySpec(normalizedSpec) else {
                showError(
                    "Invalid Virtual Display size. Use format 1920x1080/240 or leave blank for default.",
                    title: "Invalid Size"
                )
                return
            }
            dimensions = parsed
        }

        await launchAppOnVirtualDisplay(
            package: package,
            name: name,
            turnScreenOffOverride: shortcut.turnScreenOffOverride,
            dimensions: dimensions,
            profile: shortcut.profile
        )
    }

    /// "Buka" from the installed-apps manager: the same Virtual Display path
    /// as a saved shortcut, with the app's real label and no per-app
    /// overrides. The package shape is validated before anything starts.
    func openInstalledApp(package: String, name: String) async {
        let trimmedPackage = package.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard MirandroEngine.isValidAppPackageName(trimmedPackage) else {
            showStatus("Invalid package name '\(trimmedPackage)'.", isWarning: true)
            return
        }
        await launchAppOnVirtualDisplay(
            package: trimmedPackage,
            name: trimmedName.isEmpty ? trimmedPackage : trimmedName
        )
    }

    /// Shared launch path of every "Buka" action: restart or start the
    /// session as one Virtual Display pinned to the target app.
    private func launchAppOnVirtualDisplay(
        package: String,
        name: String,
        turnScreenOffOverride: Bool? = nil,
        dimensions: (width: Int, height: Int, dpi: Int?)? = nil,
        profile: AppProfile? = nil
    ) async {
        guard !isWorking else { return }

        isWorking = true
        cancelReconnect()
        stopRequestedByUser = true
        isConnecting = true
        lastConnectionFailed = false
        showStatus("Opening \(name.isEmpty ? package : name)…", autoClearAfter: nil)
        writeStatusIfNeeded()

        let shouldRecord = hasSession ? sessionRecording : recordOnNextLaunch
        var config = makeConfig(recording: shouldRecord)
        config.cameraModeEnabled = false
        config.virtualDisplayEnabled = true
        config.startAppPackage = package
        config.startAppName = name.isEmpty ? package : name
        if let turnScreenOffOverride {
            config.turnScreenOff = turnScreenOffOverride
        }
        if let dimensions {
            config.virtualDisplayWidth = dimensions.width
            config.virtualDisplayHeight = dimensions.height
            config.virtualDisplayDPI = dimensions.dpi
        }

        // Per-app profile overlays the global config last, so it always wins
        // over both the global Virtual Display settings and displaySpec above.
        if let profile {
            config = profile.applied(to: config)
        }

        let requestedMode = mode
        let reusesActiveSession = await MirandroEngine.activeSession() != nil
        let result: LaunchResult
        if reusesActiveSession {
            result = await MirandroEngine.restartSession(config: config)
        } else {
            result = await MirandroEngine.launch(
                mode: requestedMode,
                tailscaleAddress: tailscaleAddress,
                wifiAddress: wifiAddress,
                config: config,
                autoFallbackToTailscale: effectiveAutoFallbackToTailscale
            )
        }

        isConnecting = false
        isWorking = false
        let effectiveMode = result.connectedMode ?? requestedMode
        if !reusesActiveSession, let normalized = result.normalizedAddress {
            persist(normalized, for: result.succeeded ? effectiveMode : requestedMode)
        }

        guard result.succeeded else {
            if !reusesActiveSession {
                lastConnectionFailed = true
                recordConnectFailed(result)
            }
            await refreshSession()
            if hasSession {
                stopRequestedByUser = false
            }
            showStatus(result.message, isError: true)
            let title = result.failureReason == .localNetworkDenied
                ? "Local Network Permission Required"
                : "Failed to Open App"
            showError(result.message, title: title)
            writeStatusIfNeeded()
            return
        }

        recordOnNextLaunch = false
        endHistorySession(reason: "user_stop")
        if !reusesActiveSession {
            liveMode = effectiveMode
            liveViaUSB = result.connectedViaUSB
            liveAddress = result.normalizedAddress ?? ""
        }
        applySuccessfulSession(config: config, result: result)
        if let metadata = await MirandroEngine.activeSession() {
            apply(metadata: metadata)
        }
        beginHistorySession(
            mode: result.connectedViaUSB ? "USB" : effectiveMode.rawValue,
            address: result.normalizedAddress ?? (liveAddress.isEmpty ? nil : liveAddress),
            config: config,
            startedAt: liveSince,
            recordFileName: result.recordPath.map { URL(fileURLWithPath: $0).lastPathComponent },
            reconnectCount: 0
        )
        writeStatusIfNeeded()
        kickImmediateSessionProbes()
        showStatus("Opened \(config.startAppName ?? package) in Virtual Display")
    }

    func copyScrcpyCommand() {
        let config = activeConfig ?? makeConfig(recording: recordOnNextLaunch)
        let serial: String
        if !liveSerial.isEmpty {
            serial = liveSerial
        } else if activeDevices.contains(where: { $0.serial == preferredSerialOverride }) {
            serial = preferredSerialOverride
        } else {
            let address = mode == .tailscale ? tailscaleAddress : wifiAddress
            serial = (try? MirandroEngine.normalizeAddress(address))
                ?? activeDevices.first?.serial
                ?? "<device-serial>"
        }

        let command = MirandroEngine.diagnosticCommand(serial: serial, config: config)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(command, forType: .string)
        showStatus("Command copied")
    }

    private static func parseDisplaySpec(_ spec: String) -> (width: Int, height: Int, dpi: Int?)? {
        let pattern = #"^(\d{2,5})x(\d{2,5})(?:/(\d{1,4}))?$"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(spec.startIndex..<spec.endIndex, in: spec)
        guard let match = regex.firstMatch(in: spec, range: range),
              let widthRange = Range(match.range(at: 1), in: spec),
              let heightRange = Range(match.range(at: 2), in: spec),
              let width = Int(spec[widthRange]),
              let height = Int(spec[heightRange]),
              width > 0,
              height > 0 else {
            return nil
        }

        var dpi: Int?
        if match.range(at: 3).location != NSNotFound,
           let dpiRange = Range(match.range(at: 3), in: spec) {
            dpi = Int(spec[dpiRange])
            guard dpi != nil, dpi! > 0 else { return nil }
        }
        return (width, height, dpi)
    }

    // MARK: - Device actions

    func refreshPhonePINStatus() async {
        switch await PhonePINStore.containsPIN() {
        case .success(let exists):
            hasSavedPhonePIN = exists
        case .failure(let error):
            showError(error.localizedDescription, title: "Keychain Read Failed")
        }
    }

    func savePhonePIN(_ pin: String) async -> Bool {
        guard isValidPhonePIN(pin) else {
            showError("Use 4–16 digits.", title: "Invalid PIN")
            return false
        }

        switch await PhonePINStore.save(pin) {
        case .success:
            hasSavedPhonePIN = true
            isShowingPhonePINSheet = false
            showStatus("Phone PIN saved to Keychain.")
            return true
        case .failure(let error):
            showError(error.localizedDescription, title: "Failed to Save PIN")
            return false
        }
    }

    func deletePhonePIN() async {
        switch await PhonePINStore.delete() {
        case .success:
            hasSavedPhonePIN = false
            showStatus("Phone PIN removed from Keychain.")
        case .failure(let error):
            showError(error.localizedDescription, title: "Failed to Delete PIN")
        }
    }

    /// Manual "Buka kunci HP" action. Kept as a thin wrapper so the recovery
    /// wizard can reuse the exact same PIN, probe, and unlock path.
    func unlockPhone() async {
        guard !isUnlockingPhone else { return }
        isUnlockingPhone = true
        defer { isUnlockingPhone = false }

        let preferredSerial = hasSession && !liveSerial.isEmpty ? liveSerial : nil
        let outcome = await unlockPhoneWithSavedPIN(
            preferredSerial: preferredSerial,
            promptForPINSheet: true,
            announceStatus: true
        )

        switch outcome {
        case .unlocked(let message):
            showStatus(message, autoClearAfter: 4)
        case .pinMissing, .cancelled:
            // The shared flow already opened the PIN sheet, showed the error
            // dialog, or wrote the warning status line.
            break
        case .failed(let message):
            showStatus(message, isError: true, autoClearAfter: 8)
        }
    }

    /// Shared Keychain-backed unlock flow.
    ///
    /// `promptForPINSheet`/`announceStatus` are false for the recovery wizard:
    /// the wizard keeps its own status lines and must never stack a second
    /// sheet on top of itself.
    @discardableResult
    func unlockPhoneWithSavedPIN(
        preferredSerial: String?,
        promptForPINSheet: Bool,
        announceStatus: Bool
    ) async -> PhoneUnlockOutcome {
        switch await PhonePINStore.containsPIN() {
        case .success(let exists):
            hasSavedPhonePIN = exists
            guard exists else {
                if promptForPINSheet {
                    statusNotice = nil
                    isShowingPhonePINSheet = true
                }
                return .pinMissing
            }
        case .failure(let error):
            if announceStatus {
                showError(error.localizedDescription, title: "Keychain Read Failed")
            }
            return .failed(error.localizedDescription)
        }

        if announceStatus {
            showStatus("Checking lock state…", autoClearAfter: nil)
        }
        let probe = await MirandroEngine.probePhoneLock(serial: preferredSerial)
        let serial: String
        switch probe {
        case .locked(let resolvedSerial):
            serial = resolvedSerial
        case .unlocked:
            return .unlocked("Phone is already unlocked.")
        case .unknown:
            return .failed("Could not read lock state.")
        case .noDevice:
            return .failed("No device connected.")
        case .failure(let message):
            return .failed(message)
        }

        if announceStatus {
            showStatus("Verifying Mac identity…", autoClearAfter: nil)
        }
        let pin: String
        switch await PhonePINStore.readAfterAuthentication() {
        case .success(let value):
            pin = value
        case .missing:
            hasSavedPhonePIN = false
            if promptForPINSheet {
                statusNotice = nil
                isShowingPhonePINSheet = true
            }
            return .pinMissing
        case .failure(let error):
            if announceStatus {
                showError(error.localizedDescription, title: "PIN Not Read")
                showStatus("PIN was not read.", isWarning: true)
            }
            if case .authenticationCancelled = error {
                return .cancelled
            }
            return .failed(error.localizedDescription)
        }

        if announceStatus {
            showStatus("Unlocking phone…", autoClearAfter: nil)
        }
        let result = await MirandroEngine.performPhoneUnlock(serial: serial, pin: pin)
        return result.succeeded ? .unlocked(result.message) : .failed(result.message)
    }

    func screenshot() async {
        guard !isCapturingScreenshot else { return }
        isCapturingScreenshot = true
        let serial = hasSession && !liveSerial.isEmpty ? liveSerial : nil
        let result = await MirandroEngine.captureScreenshot(serial: serial)
        isCapturingScreenshot = false

        guard result.succeeded,
              let pngData = result.pngData,
              let image = NSImage(data: pngData) else {
            showError(result.message, title: "Screenshot Failed")
            return
        }

        var screenshotEvent = HistoryEvent(type: "screenshot")
        screenshotEvent.file = result.fileURL?.lastPathComponent
        recordHistory(screenshotEvent)

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        guard pasteboard.writeObjects([image]) else {
            showError(
                "Screenshot saved to \(result.fileURL?.path ?? "~/Pictures/Mirandro") but could not be copied to the clipboard.",
                title: "Clipboard Copy Failed"
            )
            return
        }
        showStatus("Screenshot saved & copied")
    }

    func sendKey(_ action: DeviceKeyAction) async {
        guard pendingKeyAction == nil else { return }
        pendingKeyAction = action
        let serial = hasSession && !liveSerial.isEmpty ? liveSerial : nil
        let result = await MirandroEngine.sendKeyEvent(action, serial: serial)
        pendingKeyAction = nil

        if result.succeeded {
            showStatus(result.message)
        } else {
            showError(result.message, title: "Command Failed")
        }
    }

    func transferFiles(urls: [URL]) async {
        guard !isTransferring else {
            showStatus("Another transfer is already in progress…", isError: true)
            return
        }
        guard !urls.isEmpty else {
            showStatus("No readable files were dropped.", isError: true)
            showError("No readable files were dropped.", title: "File Transfer Failed")
            return
        }

        isTransferring = true
        showStatus("Sending files…", autoClearAfter: nil)
        let serial = hasSession && !liveSerial.isEmpty ? liveSerial : nil
        let result = await MirandroEngine.transferFiles(urls: urls, serial: serial)
        isTransferring = false
        showStatus(result.message, isError: !result.succeeded)
        showError(
            result.message,
            title: result.succeeded ? "Transfer Complete" : "File Transfer Failed"
        )
    }

    // MARK: - Phone file browser ("File")

    @Published private(set) var phoneFileEntries: [PhoneFileEntry] = []
    /// Current directory; "" until the first listing succeeds.
    @Published private(set) var phoneFilePath = ""
    @Published private(set) var hasLoadedPhoneFiles = false
    @Published var isListingPhoneFiles = false
    /// Calm inline line when the current folder cannot be listed.
    @Published var phoneFileNotice: String?
    @Published var selectedPhoneFileNames: Set<String> = []

    @Published private(set) var isPullingPhoneFiles = false
    @Published private(set) var isFindingRecentCaptures = false
    @Published private(set) var phonePullIndex = 0
    @Published private(set) var phonePullTotal = 0
    @Published private(set) var phonePullCurrentName = ""
    /// Nil while the current item has no measurable progress.
    @Published private(set) var phonePullPercent: Int?
    @Published private(set) var phonePullSummary: String?
    @Published private(set) var phonePullDestination: URL?
    private var phonePullContext: PhonePullContext?

    /// The serial every phone-side feature works over: the live session's
    /// serial, else the first active adb device (a USB cable without a
    /// session still counts; the engine re-validates it before every
    /// command).
    var activePhoneSerial: String? {
        if hasSession, !liveSerial.isEmpty { return liveSerial }
        return activeDevices.first?.serial
    }

    /// First load when the tab appears with a connected phone.
    func ensurePhoneFilesLoaded() {
        guard !hasLoadedPhoneFiles, activePhoneSerial != nil, !isListingPhoneFiles else { return }
        Task { await loadPhoneFiles(path: "/sdcard") }
    }

    /// Lists one directory. A listing that finishes after the device went
    /// away is dropped; a failure keeps the old folder on screen and shows
    /// the short honest reason instead of an alert.
    func loadPhoneFiles(path: String) async {
        guard !isListingPhoneFiles else { return }
        guard let serial = activePhoneSerial else { return }
        let directory = normalizedPhoneFilePath(path)

        isListingPhoneFiles = true
        phoneFileNotice = nil
        let result = await MirandroEngine.listPhoneDirectory(serial: serial, path: directory)
        isListingPhoneFiles = false

        guard let currentSerial = activePhoneSerial, currentSerial == serial else { return }

        if let failure = result.failure {
            if case .noDevice = failure {
                phoneFileEntries = []
                hasLoadedPhoneFiles = false
                return
            }
            phoneFileNotice = failure.displayMessage
            return
        }

        phoneFileEntries = sortedPhoneFileEntries(result.entries)
        phoneFilePath = directory
        hasLoadedPhoneFiles = true
        selectedPhoneFileNames = []
    }

    func navigateIntoPhoneDirectory(_ entry: PhoneFileEntry) {
        guard !isPullingPhoneFiles, !entry.name.isEmpty else { return }
        let child = phoneFilePath.isEmpty
            ? "/sdcard/\(entry.name)"
            : "\(phoneFilePath)/\(entry.name)"
        Task { await loadPhoneFiles(path: child) }
    }

    func navigateToPhoneDirectory(_ path: String) {
        Task { await loadPhoneFiles(path: path) }
    }

    var canGoBackInPhoneFiles: Bool {
        phoneFilePath.split(separator: "/").count > 1
    }

    func goBackInPhoneFiles() {
        guard canGoBackInPhoneFiles else { return }
        let components = phoneFilePath.split(separator: "/").map(String.init)
        let parent = "/" + components.dropLast().joined(separator: "/")
        Task { await loadPhoneFiles(path: parent) }
    }

    /// Breadcrumb pairs for the File tab: "sdcard › DCIM › Camera", every
    /// step carrying its full path for tap navigation.
    var phoneFileBreadcrumb: [(label: String, path: String)] {
        var crumbs: [(label: String, path: String)] = [("sdcard", "/sdcard")]
        var accumulated = "/sdcard"
        for component in phoneFilePath.split(separator: "/").dropFirst() {
            accumulated += "/" + component
            crumbs.append((String(component), accumulated))
        }
        return crumbs
    }

    func togglePhoneFileSelection(_ entry: PhoneFileEntry) {
        guard !isPullingPhoneFiles else { return }
        if !selectedPhoneFileNames.insert(entry.name).inserted {
            selectedPhoneFileNames.remove(entry.name)
        }
    }

    func clearPhoneFileSelection() {
        selectedPhoneFileNames = []
    }

    var phonePullButtonTitle: String {
        selectedPhoneFileNames.isEmpty ? "Pull to Mac" : "Pull to Mac (\(selectedPhoneFileNames.count))"
    }

    func pullSelectedPhoneFiles() {
        guard !isPullingPhoneFiles else { return }
        let directory = phoneFilePath
        let items = phoneFileEntries
            .filter { selectedPhoneFileNames.contains($0.name) }
            .map { entry in
                PhonePullItem(
                    remotePath: directory.isEmpty ? "/sdcard/\(entry.name)" : "\(directory)/\(entry.name)",
                    fileName: entry.name,
                    isDirectory: entry.isDirectory,
                    sizeBytes: entry.isDirectory ? nil : entry.sizeBytes
                )
            }
        guard !items.isEmpty else {
            showStatus("Select files first, then click Pull to Mac.", isWarning: true)
            return
        }
        startPhonePull(items: items)
    }

    /// Shortcut: the newest 5 photos/screenshots, no browsing needed.
    func pullRecentPhoneCaptures() {
        guard !isPullingPhoneFiles, !isFindingRecentCaptures else { return }
        guard let serial = activePhoneSerial else {
            showStatus("Phone is not connected.", isWarning: true)
            return
        }
        isFindingRecentCaptures = true
        Task { [weak self] in
            let result = await MirandroEngine.recentPhoneCaptures(serial: serial)
            guard let self else { return }
            self.isFindingRecentCaptures = false
            if let failure = result.failure {
                self.showStatus("Could not read recent photos: \(failure.displayMessage)", isWarning: true)
                return
            }
            guard !result.items.isEmpty else {
                self.showStatus("No recent photos or screenshots found.")
                return
            }
            self.startPhonePull(items: result.items)
        }
    }

    func cancelPhonePull() {
        phonePullContext?.cancel()
    }

    func openPhonePullsFolder() {
        let directory = phonePullDestination ?? MirandroEngine.phonePullsDirectory()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        NSWorkspace.shared.open(directory)
    }

    // MARK: Phone file browser internals

    private func normalizedPhoneFilePath(_ path: String) -> String {
        var normalized = path.trimmingCharacters(in: .whitespacesAndNewlines)
        while normalized.count > 1, normalized.hasSuffix("/") {
            normalized.removeLast()
        }
        return normalized.isEmpty ? "/sdcard" : normalized
    }

    /// Folders first, then by name (case-insensitive).
    private func sortedPhoneFileEntries(_ entries: [PhoneFileEntry]) -> [PhoneFileEntry] {
        entries.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory { return lhs.isDirectory }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    private func startPhonePull(items: [PhonePullItem]) {
        guard !isPullingPhoneFiles, !items.isEmpty, let serial = activePhoneSerial else { return }

        isPullingPhoneFiles = true
        phonePullTotal = items.count
        phonePullIndex = 0
        phonePullPercent = nil
        phonePullSummary = nil
        phonePullCurrentName = items.first?.fileName ?? ""
        let context = PhonePullContext()
        phonePullContext = context
        let names = items.map(\.fileName)

        Task { [weak self] in
            let result = await MirandroEngine.pullPhoneItems(
                serial: serial,
                items: items,
                context: context
            ) { [weak self] index, percent in
                Task { @MainActor in
                    self?.handlePhonePullProgress(index: index, percent: percent, names: names)
                }
            }
            self?.finishPhonePull(result)
        }
    }

    /// Progress hops: a percent-less report marks the start of an item
    /// (indeterminate), numbers only ever grow within one item.
    private func handlePhonePullProgress(index: Int, percent: Int?, names: [String]) {
        guard isPullingPhoneFiles else { return }
        if index < names.count {
            phonePullCurrentName = names[index]
        }
        if let percent {
            phonePullPercent = max(percent, phonePullPercent ?? 0)
        } else {
            phonePullIndex = index
            phonePullPercent = nil
        }
    }

    private func finishPhonePull(_ result: PhonePullResult) {
        isPullingPhoneFiles = false
        phonePullContext = nil
        phonePullPercent = nil
        if result.pulledCount > 0 {
            phonePullDestination = result.destination
        } else if let message = result.message {
            showStatus(message, isError: true)
        }

        if result.cancelled {
            phonePullSummary = result.pulledCount > 0
                ? "Cancelled · \(result.pulledCount) file\(result.pulledCount == 1 ? "" : "s") saved."
                : "Cancelled."
        } else if result.pulledCount > 0 {
            phonePullSummary = result.failedNames.isEmpty
                ? "Done: \(result.pulledCount) file\(result.pulledCount == 1 ? "" : "s")."
                : "Done: \(result.pulledCount) file\(result.pulledCount == 1 ? "" : "s") · \(result.failedNames.count) failed."
        } else {
            phonePullSummary = "No files were pulled."
        }
    }

    // MARK: - Files, diagnostics, and feedback

    func openRecordingsFolder() {
        let directory = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Movies", isDirectory: true)
            .appendingPathComponent("Mirandro", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        NSWorkspace.shared.open(directory)
    }

    func openScreenshotsFolder() {
        let directory = MirandroEngine.screenshotsDirectory()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        NSWorkspace.shared.open(directory)
    }

    func openTailscaleApp() {
        guard tailscaleCLIPath == MirandroEngine.tailscaleCLIPaths.first else { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications/Tailscale.app"))
    }

    func openLog() {
        NSWorkspace.shared.open(MirandroEngine.logFileURL(creatingIfNeeded: true))
    }

    func quitLauncher() {
        // Quitting Mirandro must never be mistaken for a drop, and pending
        // retries must not fire while the app is going away.
        handleApplicationWillQuit()
        NSApp.terminate(nil)
    }

    func showStatus(
        _ message: String,
        isError: Bool = false,
        isWarning: Bool = false,
        autoClearAfter seconds: TimeInterval? = 3
    ) {
        statusGeneration += 1
        let generation = statusGeneration
        statusNotice = message
        statusIsError = isError
        statusIsWarning = !isError && isWarning

        guard let seconds else { return }
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            guard generation == statusGeneration else { return }
            statusNotice = nil
        }
    }

    func showError(_ message: String, title: String) {
        errorTitle = title
        errorMessage = message
        isShowingError = true
    }

    // MARK: - Unexpected drop handling & auto-reconnect

    /// A session ended without a user-requested stop. Tell the user once and,
    /// when auto-reconnect is on, retry through the existing connect + launch
    /// path with backoff. The backoff itself lives in the tick timer, not in
    /// a `Task.sleep`, so no wedged or throttled concurrency timer can ever
    /// stall the retries.
    private func handleDrop(plan: ReconnectPlan) {
        guard autoReconnectEnabled else {
            sendNotification("Connection to phone dropped.")
            showStatus("Connection to phone dropped.", isWarning: true, autoClearAfter: 6)
            return
        }

        sendNotification("Connection to phone dropped. Reconnecting…")
        reconnectPlan = plan
        reconnectAttemptCount = 0
        reconnectInFlightSince = nil
        reconnectNextAttemptAt = Date().addingTimeInterval(Self.reconnectBackoff[0])
        reconnectStatusActive = true
        showStatus(
            "Reconnecting… (1/\(Self.reconnectBackoff.count))",
            isWarning: true,
            autoClearAfter: nil
        )
        tickLogger.append(
            "RECONNECT schedule first attempt in \(Int(Self.reconnectBackoff[0]))s"
        )
    }

    /// Snapshot of the connection that must be restored after a drop.
    /// Recording is never resumed automatically.
    private func makeReconnectPlan() -> ReconnectPlan? {
        guard hasSession else { return nil }

        var config = activeConfig ?? makeConfig(recording: false)
        config.recordEnabled = false

        let fallbackAddress = liveMode == .tailscale ? tailscaleAddress : wifiAddress
        let rawAddress = liveAddress.isEmpty ? fallbackAddress : liveAddress
        let address = (try? MirandroEngine.normalizeAddress(rawAddress)) ?? fallbackAddress

        return ReconnectPlan(
            mode: liveMode,
            address: address,
            config: config,
            droppedRecording: sessionRecording
        )
    }

    /// Runs from the tick: starts the attempt when its backoff deadline has
    /// passed, and expires an attempt that never finished so a wedged engine
    /// call can never stall the retry schedule.
    private func driveReconnectSchedule(now: Date) {
        guard reconnectPlan != nil else { return }

        if let since = reconnectInFlightSince {
            let age = now.timeIntervalSince(since)
            guard age > 60 else { return }
            tickLogger.append("EXPIRED reconnect-attempt age=\(Int(age))s")
            reconnectInFlightSince = nil
            reconnectAttemptFailed(reason: "attempt timed out after 60 seconds")
            return
        }

        guard let due = reconnectNextAttemptAt, now >= due else { return }
        startReconnectAttempt()
    }

    /// Fired when the network path is restored or the Mac wakes up: skip the
    /// remaining backoff wait, but never interrupt an attempt in flight.
    private func triggerReconnectAttemptNow() {
        guard reconnectPlan != nil, reconnectInFlightSince == nil else { return }
        reconnectNextAttemptAt = Date()
    }

    private func startReconnectAttempt() {
        guard let plan = reconnectPlan else { return }
        guard autoReconnectEnabled else {
            cancelReconnect()
            return
        }

        reconnectAttemptCount += 1
        reconnectInFlightSince = Date()
        reconnectNextAttemptAt = nil
        reconnectStatusActive = true
        var attemptEvent = HistoryEvent(type: "reconnect_attempt")
        attemptEvent.n = reconnectAttemptCount
        recordHistory(attemptEvent)
        showStatus(
            "Reconnecting… (\(reconnectAttemptCount)/\(Self.reconnectBackoff.count))",
            isWarning: true,
            autoClearAfter: nil
        )
        tickLogger.append(
            "RECONNECT attempt=\(reconnectAttemptCount)/\(Self.reconnectBackoff.count) start"
        )

        let mode = plan.mode
        let address = plan.address
        let config = plan.config
        let fallbackToTailscale = effectiveAutoFallbackToTailscale

        Task { [weak self] in
            // The same launch path as "Start Mirror": clears a stale offline
            // entry, runs `adb connect` with the normal timeout, then
            // relaunches scrcpy with the remembered configuration.
            let result = await MirandroEngine.launch(
                mode: mode,
                tailscaleAddress: mode == .tailscale
                    ? address
                    : self?.tailscaleAddress ?? MirandroEngine.defaultTailscaleAddress,
                wifiAddress: mode == .wifiIP
                    ? address
                    : self?.wifiAddress ?? MirandroEngine.defaultWifiAddress,
                config: config,
                autoFallbackToTailscale: fallbackToTailscale
            )

            // A user action cancelled the retries while the engine was
            // working; abandoning the result here can never fight the user's
            // own launch, which stops any leftover session before starting
            // its own.
            guard let self, self.reconnectPlan != nil, !Task.isCancelled else { return }
            self.reconnectInFlightSince = nil
            guard self.autoReconnectEnabled else {
                self.cancelReconnect()
                return
            }

            if result.succeeded {
                self.finishReconnectSuccess(plan: plan, result: result)
            } else {
                self.reconnectAttemptFailed(reason: result.message)
            }
        }
    }

    private func reconnectAttemptFailed(reason: String) {
        guard reconnectPlan != nil else { return }

        var failedEvent = HistoryEvent(type: "reconnect_failed")
        failedEvent.n = reconnectAttemptCount
        failedEvent.reason = reason
        recordHistory(failedEvent)

        guard reconnectAttemptCount < Self.reconnectBackoff.count else {
            finishReconnectExhausted(reason: reason)
            return
        }

        let delay = Self.reconnectBackoff[min(reconnectAttemptCount, Self.reconnectBackoff.count - 1)]
        reconnectNextAttemptAt = Date().addingTimeInterval(delay)
        tickLogger.append(
            "RECONNECT attempt=\(reconnectAttemptCount) failed; next in \(Int(delay))s"
        )
    }

    private func finishReconnectSuccess(plan: ReconnectPlan, result: LaunchResult) {
        let attemptsUsed = reconnectAttemptCount
        reconnectPlan = nil
        reconnectAttemptCount = 0
        reconnectInFlightSince = nil
        reconnectNextAttemptAt = nil
        reconnectStatusActive = false
        tickLogger.append("RECONNECT success")

        recordHistory(HistoryEvent(type: "reconnect_success"))

        let effectiveMode = result.connectedMode ?? plan.mode
        recordOnNextLaunch = false
        liveMode = effectiveMode
        liveViaUSB = result.connectedViaUSB
        liveAddress = result.normalizedAddress ?? plan.address

        applySuccessfulSession(config: plan.config, result: result)
        beginHistorySession(
            mode: result.connectedViaUSB ? "USB" : effectiveMode.rawValue,
            address: result.normalizedAddress ?? plan.address,
            config: plan.config,
            startedAt: liveSince,
            recordFileName: result.recordPath.map { URL(fileURLWithPath: $0).lastPathComponent },
            reconnectCount: attemptsUsed
        )
        writeStatusIfNeeded()
        kickImmediateSessionProbes()

        let suffix = plan.droppedRecording ? " Recording was not resumed." : ""
        sendNotification("Reconnected.\(suffix)")
        showStatus("Reconnected.\(suffix)", autoClearAfter: 5)
    }

    private func finishReconnectExhausted(reason: String) {
        reconnectPlan = nil
        reconnectAttemptCount = 0
        reconnectInFlightSince = nil
        reconnectNextAttemptAt = nil
        reconnectStatusActive = false
        tickLogger.append("RECONNECT exhausted after \(Self.reconnectBackoff.count) attempts")

        // The header falls back to "Idle" on its own; the status area keeps
        // the honest reason for a moment.
        showStatus("Reconnect failed: \(reason)", isError: true, autoClearAfter: 10)
        sendNotification(
            "Failed to reconnect after \(Self.reconnectBackoff.count) attempts."
        )
    }

    /// Stops every pending or in-flight reconnect activity. Called from all
    /// explicit user actions so automatic retries can never fight the user.
    private func cancelReconnect() {
        if reconnectPlan != nil {
            tickLogger.append("RECONNECT cancelled by user action")
        }
        reconnectPlan = nil
        reconnectAttemptCount = 0
        reconnectInFlightSince = nil
        reconnectNextAttemptAt = nil
        if reconnectStatusActive {
            reconnectStatusActive = false
            statusNotice = nil
        }
    }

    /// One macOS notification per drop event via the existing osascript
    /// mechanism, gated by "Notifikasi koneksi terputus".
    private func sendNotification(_ text: String) {
        guard dropNotificationsEnabled else { return }
        let escaped = text
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = [
            "-e",
            "display notification \"\(escaped)\" with title \"Mirandro\""
        ]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
    }

    // MARK: - System event sources (no extra polling loop)

    /// NWPathMonitor plus NSWorkspace/NSApplication observers, started together
    /// with the shared polling loop. They only nudge the existing session
    /// check; they never poll on their own.
    private func startSystemMonitors() {
        guard pathMonitor == nil else { return }

        let bridge = SystemEventBridge(store: self)

        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [bridge] path in
            let satisfied = path.status == .satisfied
            Task { @MainActor in
                bridge.store?.networkPathChanged(satisfied: satisfied)
            }
        }
        monitor.start(queue: DispatchQueue(label: "mirandro.network-path"))
        pathMonitor = monitor

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [bridge] _ in
            Task { @MainActor in
                bridge.store?.systemDidWake()
            }
        }

        terminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [bridge] _ in
            // Synchronous on purpose: a Task scheduled during termination may
            // never run, and quitting must flush the battery history first.
            MainActor.assumeIsolated {
                bridge.store?.handleApplicationWillQuit()
            }
        }
    }

    /// A Wi-Fi/network change: re-check liveness synchronously right away,
    /// and when the path is satisfied again, skip the remaining reconnect
    /// backoff.
    func networkPathChanged(satisfied: Bool) {
        tickLogger.append("PATH satisfied=\(satisfied)")
        if satisfied {
            triggerReconnectAttemptNow()
        }
        verifyLivenessLocally()
        classifyPendingExit(now: Date())
    }

    /// After wake: reset every in-flight flag (stale results are discarded by
    /// the session token bump), restart the timer, verify immediately, and
    /// verify again after the ~3 s grace period the network usually needs.
    func systemDidWake() {
        tickLogger.append("WAKE didWakeNotification")
        resetProbeFlags()
        sessionToken = UUID()
        restartTickTimer()
        verifyLivenessLocally()
        classifyPendingExit(now: Date())

        Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard let self, !Task.isCancelled else { return }
            self.tickLogger.append("WAKE +3s re-verification")
            self.verifyLivenessLocally()
            self.classifyPendingExit(now: Date())
            self.scheduleAsyncConfirmation(now: Date())
            self.triggerReconnectAttemptNow()
        }
    }

    /// Quitting Mirandro must never be mistaken for a drop.
    func handleApplicationWillQuit() {
        guard !didHandleWillQuit else { return }
        didHandleWillQuit = true
        tickLogger.append("QUIT willTerminate")
        stopRequestedByUser = true
        cancelReconnect()
        if activeHistorySession != nil {
            endHistorySession(reason: "quit")
        }
        recordHistory(HistoryEvent(type: "app_quit"))
        batteryHistory.flush()
        writeStatusIfNeeded(force: true, appRunning: false)
        MirandroEngine.shutdownManagedAdbServer()
    }
}

// MARK: - Reconnect support types

/// Snapshot of the last active connection, taken the moment a session drops
/// unexpectedly. Used to restore the same mode, target, and configuration —
/// never the recording.
private struct ReconnectPlan {
    let mode: ConnectionMode
    let address: String
    let config: SessionConfig
    let droppedRecording: Bool
}

/// Forwards nonisolated system callbacks (NWPathMonitor, NSWorkspace,
/// NSApplication) into the @MainActor store. `@unchecked Sendable` is safe
/// here: the only shared state is a weak reference, and the store is only
/// ever touched from a MainActor-isolated task.
private final class SystemEventBridge: @unchecked Sendable {
    weak var store: MirandroStore?
    init(store: MirandroStore) { self.store = store }
}

/// Tiny append-only diagnostic log at /tmp/mirandro-tick.log (truncated once
/// it passes ~200 KB) so a future stall can be pinpointed from its last
/// lines: one line per tick plus one line per wake, path change, and session
/// end with its reason. All calls happen on the main actor.
private final class TickLogger {
    private static let path = "/tmp/mirandro-tick.log"
    private static let sizeLimit = 200 * 1024

    private let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    private var handle: FileHandle?
    private var byteCount = 0

    init() {
        byteCount = (try? FileManager.default.attributesOfItem(atPath: Self.path))?[.size] as? Int ?? 0
    }

    func append(_ line: String) {
        if byteCount > Self.sizeLimit {
            truncate()
        }

        let data = Data((formatter.string(from: Date()) + " " + line + "\n").utf8)
        if handle == nil {
            guard FileManager.default.createFile(atPath: Self.path, contents: nil),
                  let opened = FileHandle(forWritingAtPath: Self.path) else {
                return
            }
            handle = opened
        }

        _ = try? handle?.seekToEnd()
        _ = try? handle?.write(contentsOf: data)
        byteCount += data.count
    }

    private func truncate() {
        try? handle?.close()
        handle = nil
        try? FileManager.default.removeItem(atPath: Self.path)
        byteCount = 0
    }
}
