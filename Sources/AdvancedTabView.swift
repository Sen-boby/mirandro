import SwiftUI

struct AdvancedTabView: View {
    @EnvironmentObject private var store: MirandroStore
    @AppStorage("showMenuBarIcon") private var showMenuBarIcon = true
    @AppStorage("autoReconnectEnabled") private var autoReconnect = true
    @AppStorage("dropNotificationsEnabled") private var dropNotifications = true
    @AppStorage("autoQualitySuggestionEnabled") private var autoQualitySuggestion = true
    @AppStorage("chargeReminderEnabled") private var chargeReminderEnabled = true
    @AppStorage("chargeReminderThreshold") private var chargeReminderThreshold = 85
    @State private var recordingHotkey: HotkeyAction?
    @State private var hotkeyValidationMessage: String?

    // "Opsi scrcpy lainnya" (collapsible section).
    @AppStorage("scrcpyViewOnly") private var scrcpyViewOnly = false
    @AppStorage("scrcpyAlwaysOnTop") private var scrcpyAlwaysOnTop = false
    @AppStorage("scrcpyStartFullscreen") private var scrcpyStartFullscreen = false
    @AppStorage("scrcpyDisableScreensaver") private var scrcpyDisableScreensaver = false
    @AppStorage("scrcpyTimeLimitMinutes") private var scrcpyTimeLimitMinutes = 0
    @AppStorage("scrcpyAudioSourceRaw") private var scrcpyAudioSourceRaw = SessionConfig.AudioSource.output.rawValue
    @AppStorage("scrcpyDisplayId") private var scrcpyDisplayId = 0
    @State private var scrcpyOptionsExpanded = false
    @State private var showsHistorySheet = false
    @State private var showsExportSheet = false
    @State private var showDeleteHistoryConfirmation = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            MirandroSection("General") {
                MirandroToggleRow("Show Menu Bar icon", isOn: $showMenuBarIcon)
                MirandroToggleRow(
                    "Auto-reconnect",
                    isOn: $autoReconnect,
                    note: "When the connection drops unexpectedly (Wi-Fi change, Mac sleep, network switch), Mirandro retries up to 5 times."
                )
                MirandroToggleRow(
                    "Auto-fallback to Tailscale",
                    isOn: store.binding(\.autoFallbackToTailscale),
                    note: store.hasConfiguredTailscaleAddress
                        ? "If Wi-Fi connection fails, automatically retry via your configured Tailscale address."
                        : "Configure a Tailscale address in the Control tab to enable this option.",
                    disabled: !store.hasConfiguredTailscaleAddress
                )
                MirandroToggleRow(
                    "Disconnect notifications",
                    isOn: $dropNotifications,
                    note: "macOS notifications when the connection drops, reconnects, or fails to reconnect."
                )
                MirandroToggleRow(
                    "Auto quality suggestion",
                    isOn: $autoQualitySuggestion,
                    note: "When the connection struggles, Mirandro suggests stepping quality down once. Never applied automatically; shown at most once per session."
                )
            }

            Divider()
            MirandroSection("Shortcuts") {
                VStack(alignment: .leading, spacing: 10) {
                    MirandroToggleRow(
                        "Enable global shortcuts",
                        isOn: store.binding(\.globalHotkeysEnabled),
                        note: "Works while other apps are focused and when the Mirandro window is closed."
                    )

                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(HotkeyAction.allCases) { action in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 10) {
                                    Text(action.displayName)
                                        .font(AppFont.ui(size: 11.5))
                                    if store.hotkeyConflicts.contains(action) {
                                        Text("Conflict")
                                            .font(AppFont.ui(size: 10, weight: .semibold))
                                            .foregroundStyle(AppPalette.softRed)
                                    }
                                    Spacer(minLength: 8)
                                    HotkeyRecorderButton(
                                        action: action,
                                        combo: store.hotkeyCombos[action] ?? action.defaultCombo,
                                        recordingAction: $recordingHotkey,
                                        validationMessage: $hotkeyValidationMessage
                                    )
                                    .disabled(!store.globalHotkeysEnabled)
                                }
                                if let error = store.hotkeyRegistrationErrors[action] {
                                    Text(error)
                                        .font(AppFont.ui(size: 10))
                                        .foregroundStyle(AppPalette.softRed)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                    .opacity(store.globalHotkeysEnabled ? 1 : 0.45)

                    Text(hotkeyValidationMessage ?? "Click a shortcut to change it. Press Esc to cancel; at least one modifier key is required.")
                        .font(AppFont.ui(size: 10))
                        .foregroundStyle(hotkeyValidationMessage == nil ? .secondary : AppPalette.softRed)
                        .fixedSize(horizontal: false, vertical: true)

                    MirandroToggleRow(
                        "Allow mirandro:// commands",
                        isOn: store.binding(\.urlCommandsEnabled),
                        note: "Limited to start, stop, screenshot, record/toggle, and open for saved apps. Max one command per second."
                    )
                }
            }

            Divider()
            MirandroSection("Battery") {
                MirandroToggleRow(
                    "Charge limit reminder",
                    isOn: $chargeReminderEnabled,
                    note: "Sends one notification per charge cycle when the phone reaches the limit below. Unplugging or dropping 5% below the limit re-arms it."
                )
                if chargeReminderEnabled {
                    HStack(spacing: 10) {
                        Text("Limit (%)").font(AppFont.ui(size: 12.5))
                        Spacer(minLength: 8)
                        Stepper(
                            value: $chargeReminderThreshold,
                            in: 60...100,
                            step: 5
                        ) {
                            Text("\(chargeReminderThreshold)")
                                .font(AppFont.mono(size: 12))
                                .monospacedDigit()
                        }
                        .accessibilityLabel("Charge reminder percentage limit")
                        Text("60–100")
                            .font(AppFont.mono(size: 10))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Divider()
            MirandroSection("Security") {
                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 8) {
                        Button("Save Phone PIN…") {
                            store.isShowingPhonePINSheet = true
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button("Delete PIN") {
                            Task { await store.deletePhonePIN() }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .foregroundStyle(AppPalette.softRed)
                        .disabled(!store.hasSavedPhonePIN)
                        Spacer(minLength: 0)
                    }
                    Text("PIN is stored in macOS Keychain. Mirandro prompts for Touch ID or your Mac password every time it is used.")
                        .font(AppFont.ui(size: 10))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Divider()
            MirandroSection("Custom Quality") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .bottom, spacing: 12) {
                        MirandroLabeledNumberField(
                            title: "Max size",
                            value: store.binding(\.customMaxSize),
                            unit: "px"
                        )
                        MirandroLabeledNumberField(
                            title: "Bitrate",
                            value: store.binding(\.customBitrateMbps),
                            unit: "Mbps"
                        )
                        MirandroLabeledNumberField(
                            title: "Max FPS",
                            value: store.binding(\.customMaxFPS),
                            unit: "fps"
                        )
                    }

                    HStack(spacing: 10) {
                        Text("Video codec").font(AppFont.ui(size: 12))
                        Spacer(minLength: 8)
                        Picker("Video codec", selection: store.binding(\.videoCodecRaw)) {
                            Text("H.264").tag(SessionConfig.VideoCodec.h264.rawValue)
                            Text("H.265").tag(SessionConfig.VideoCodec.h265.rawValue)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .tint(Color(nsColor: .tertiaryLabelColor))
                        .frame(width: 120)
                    }
                    Text("H.265 can save bitrate; not all phones encode it reliably. Applies to all presets.")
                        .font(AppFont.ui(size: 10))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(alignment: .bottom, spacing: 12) {
                        MirandroLabeledNumberField(
                            title: "Video buffer",
                            value: store.binding(\.videoBufferMs),
                            unit: "ms"
                        )
                        Text("0–200")
                            .font(AppFont.mono(size: 10))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Text("0 = lowest latency. 30–100 ms smooths video on unstable networks.")
                        .font(AppFont.ui(size: 10))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(store.hasSession
                         ? "New values apply when you restart the active session. Size 0 means native resolution."
                         : "Editing here selects the Custom preset. Size 0 means native resolution.")
                        .font(AppFont.ui(size: 10))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Divider()
            MirandroSection("Recording & Audio") {
                recordingControls
            }

            Divider()
            MirandroSection("Screenshots") {
                MirandroFolderRow(title: "Screenshots folder", path: "~/Pictures/Mirandro") {
                    store.openScreenshotsFolder()
                }
            }

            Divider()
            MirandroSection("Input & Display") {
                inputControls
            }

            Divider()
            scrcpyOptionsControls

            Divider()
            MirandroSection("Camera") {
                cameraControls
            }

            Divider()
            MirandroSection("History") {
                VStack(alignment: .leading, spacing: 8) {
                    Text(store.sevenDayHistorySummary())
                        .font(AppFont.mono(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        Button("View history…") {
                            showsHistorySheet = true
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        Button("Export Markdown…") {
                            showsExportSheet = true
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        Button("Clear history") {
                            showDeleteHistoryConfirmation = true
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .foregroundStyle(AppPalette.softRed)
                        Spacer(minLength: 0)
                    }
                }
            }

            Divider()
            MirandroSection("Diagnostics") {
                diagnosticControls
            }
        }
        .task { await store.refreshPhonePINStatus() }
        .sheet(isPresented: $showsHistorySheet) {
            HistorySessionsSheet()
                .environmentObject(store)
        }
        .sheet(isPresented: $showsExportSheet) {
            HistoryExportSheet()
                .environmentObject(store)
        }
        .confirmationDialog(
            "Clear history?",
            isPresented: $showDeleteHistoryConfirmation,
            titleVisibility: .visible
        ) {
            Button("Clear history", role: .destructive) {
                store.clearHistory()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("All recorded sessions, drops, reconnects, and screenshots will be removed. This cannot be undone.")
        }
        .onChange(of: recordingHotkey) { _, action in
            store.hotkeyCaptureActive = action != nil
        }
        .onDisappear {
            recordingHotkey = nil
            store.hotkeyCaptureActive = false
        }
    }

    private var recordingControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("Format").font(AppFont.ui(size: 12))
                Spacer(minLength: 8)
                Picker("Recording format", selection: store.binding(\.recordFormatRaw)) {
                    Text(".mkv").tag(SessionConfig.RecordFormat.mkv.rawValue)
                    Text(".mp4").tag(SessionConfig.RecordFormat.mp4.rawValue)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .tint(Color(nsColor: .tertiaryLabelColor))
                .frame(width: 120)
            }

            HStack(spacing: 10) {
                Text("Recording orientation").font(AppFont.ui(size: 12))
                Spacer(minLength: 8)
                Picker("Recording orientation", selection: store.binding(\.recordOrientationRaw)) {
                    ForEach(RecordOrientation.allCases) { orientation in
                        Text(orientation.displayName).tag(orientation.rawValue)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .frame(width: 112)
                .monospacedDigit()
            }

            MirandroToggleRow(
                "Mute Mac while recording (--no-audio-playback)",
                isOn: store.binding(\.noAudioPlayback),
                note: store.audioEnabled ? "Audio is still captured in the recording; local Mac playback is muted." : "Enable Phone audio in the Control tab to use this option.",
                disabled: !store.audioEnabled
            )

            MirandroFolderRow(title: "Recordings folder", path: "~/Movies/Mirandro") {
                store.openRecordingsFolder()
            }
        }
    }

    private var inputControls: some View {
        VStack(alignment: .leading, spacing: 9) {
            MirandroToggleRow(
                "Two-way clipboard",
                isOn: store.binding(\.clipboardAutosync),
                note: scrcpyViewOnly ? "Disabled while View-only is on." : nil,
                disabled: scrcpyViewOnly
            )
            MirandroToggleRow("Disable mouse hover", isOn: store.binding(\.disableMouseHover))
            MirandroToggleRow(
                "Virtual Display",
                isOn: virtualDisplayBinding,
                note: store.cameraModeEnabled ? "Automatically disabled during camera mode." : nil,
                disabled: store.cameraModeEnabled
            )

            if store.virtualDisplayEnabled && !store.cameraModeEnabled {
                HStack(spacing: 6) {
                    MirandroCompactNumberField(
                        value: store.binding(\.virtualDisplayWidth),
                        width: 58,
                        accessibilityTitle: "Virtual Display width"
                    )
                    Text("×").foregroundStyle(.secondary)
                    MirandroCompactNumberField(
                        value: store.binding(\.virtualDisplayHeight),
                        width: 58,
                        accessibilityTitle: "Virtual Display height"
                    )
                    Text("/").foregroundStyle(.secondary)
                    MirandroCompactNumberField(
                        value: store.binding(\.virtualDisplayDPI),
                        width: 48,
                        accessibilityTitle: "Virtual Display DPI"
                    )
                    Text("DPI")
                        .font(AppFont.ui(size: 10))
                        .foregroundStyle(.secondary)
                }
            }

            MirandroToggleRow(
                "Physical keyboard & mouse (HID / uhid)",
                isOn: store.binding(\.hidInputEnabled),
                note: scrcpyViewOnly ? "Disabled while View-only is on." : nil,
                disabled: scrcpyViewOnly
            )
            Text("Cursor is captured on the phone when active; press left Cmd or Alt to release.")
                .font(AppFont.ui(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var cameraControls: some View {
        VStack(alignment: .leading, spacing: 9) {
            MirandroToggleRow("Camera mirroring", isOn: store.binding(\.cameraModeEnabled))

            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 10) {
                    Text("Facing").font(AppFont.ui(size: 12))
                    Spacer(minLength: 8)
                    Picker("Camera facing", selection: store.binding(\.cameraFacingRaw)) {
                        Text("Back").tag(SessionConfig.CameraFacing.back.rawValue)
                        Text("Front").tag(SessionConfig.CameraFacing.front.rawValue)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .tint(Color(nsColor: .tertiaryLabelColor))
                    .frame(width: 154)
                }

                HStack {
                    Button {
                        Task { await store.loadCameraOptions() }
                    } label: {
                        HStack(spacing: 6) {
                            if store.isFetchingCameras {
                                ProgressView().controlSize(.mini)
                            }
                            Text("Load Cameras")
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(store.isFetchingCameras)
                    Spacer(minLength: 0)
                }

                HStack(spacing: 10) {
                    Text("Camera ID").font(AppFont.ui(size: 12))
                    Spacer(minLength: 8)
                    Picker("Camera ID", selection: store.binding(\.cameraId)) {
                        Text("Auto (facing)").tag("")
                        if !store.cameraId.isEmpty,
                           !store.availableCameras.contains(where: { $0.id == store.cameraId }) {
                            Text("Saved · \(store.cameraId)").tag(store.cameraId)
                        }
                        ForEach(store.availableCameras) { camera in
                            Text(camera.displayName).tag(camera.id)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .frame(maxWidth: 235)
                    .lineLimit(1)
                }

                HStack(spacing: 10) {
                    Text("Size").font(AppFont.ui(size: 12))
                    Spacer(minLength: 8)
                    if store.availableCameraSizes.isEmpty {
                        TextField("Default (e.g. 1920x1080)", text: store.binding(\.cameraSize))
                            .textFieldStyle(.roundedBorder)
                            .font(AppFont.mono(size: 11))
                            .monospacedDigit()
                            .frame(width: 205)
                    } else {
                        Picker("Camera size", selection: store.binding(\.cameraSize)) {
                            Text("Default").tag("")
                            if !store.cameraSize.isEmpty,
                               !store.availableCameraSizes.contains(store.cameraSize) {
                                Text("Saved · \(store.cameraSize)").tag(store.cameraSize)
                            }
                            ForEach(store.availableCameraSizes, id: \.self) { size in
                                Text(size).tag(size)
                            }
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()
                        .frame(width: 160)
                        .monospacedDigit()
                    }
                }

                HStack(spacing: 10) {
                    Text("Camera FPS")
                        .font(AppFont.ui(size: 12))
                    Spacer(minLength: 8)
                    MirandroCompactNumberField(
                        value: store.binding(\.cameraFps),
                        width: 58,
                        accessibilityTitle: "Camera FPS"
                    )
                    Text("0 = default")
                        .font(AppFont.mono(size: 10))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                MirandroToggleRow("Camera torch (Flashlight)", isOn: store.binding(\.cameraTorch))
            }
            .disabled(!store.cameraModeEnabled)
            .opacity(store.cameraModeEnabled ? 1 : 0.45)

            Text("Camera ID overrides the facing option. Screen-off and Virtual Display are disabled in camera mode.")
                .font(AppFont.ui(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var diagnosticControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button("Open Log") { store.openLog() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Button("Copy scrcpy Command") { store.copyScrcpyCommand() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Spacer(minLength: 0)
            }
            Text("/tmp/mirandro.log")
                .font(AppFont.mono(size: 10))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)

            HStack {
                Button {
                    Task { await store.cleanupOfflineDevices() }
                } label: {
                    if store.isCleaningOffline {
                        ProgressView().controlSize(.mini)
                    } else {
                        Text("Clean Offline Connections")
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(store.isCleaningOffline)
                Text("\(store.offlineNetworkDevices.count) detected")
                    .font(AppFont.mono(size: 10))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
        }
    }

    private var virtualDisplayBinding: Binding<Bool> {
        Binding(
            get: { store.cameraModeEnabled ? false : store.virtualDisplayEnabled },
            set: { store.virtualDisplayEnabled = $0 }
        )
    }

    // MARK: - Opsi scrcpy lainnya

    private var scrcpyOptionsControls: some View {
        DisclosureGroup(isExpanded: $scrcpyOptionsExpanded) {
            VStack(alignment: .leading, spacing: 9) {
                MirandroToggleRow(
                    "View-only (no control)",
                    isOn: $scrcpyViewOnly,
                    note: scrcpyViewOnly
                        ? "While active: Two-way clipboard, Physical keyboard & mouse (HID), Turn screen off, and Stay awake are disabled."
                        : nil
                )

                MirandroToggleRow("Always on top", isOn: $scrcpyAlwaysOnTop)
                MirandroToggleRow("Start in fullscreen", isOn: $scrcpyStartFullscreen)
                MirandroToggleRow("Disable Mac screensaver while mirroring", isOn: $scrcpyDisableScreensaver)

                HStack(spacing: 10) {
                    Text("Session time limit (minutes)")
                        .font(AppFont.ui(size: 12.5))
                    Spacer(minLength: 8)
                    MirandroCompactNumberField(
                        value: timeLimitBinding,
                        width: 58,
                        accessibilityTitle: "Session time limit in minutes"
                    )
                    Text("0 = off")
                        .font(AppFont.mono(size: 10))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Text("Session stops cleanly when the limit is reached, without auto-reconnecting.")
                    .font(AppFont.ui(size: 10))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 10) {
                    Text("Audio source").font(AppFont.ui(size: 12))
                    Spacer(minLength: 8)
                    Picker("Audio source", selection: audioSourceBinding) {
                        Text("Phone audio (output)").tag(SessionConfig.AudioSource.output.rawValue)
                        Text("Phone mic (mic)").tag(SessionConfig.AudioSource.mic.rawValue)
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .frame(width: 185)
                    .disabled(!store.audioEnabled)
                }
                Text(store.audioEnabled
                     ? "Output forwards all phone audio and mutes the phone speaker; mic captures the phone microphone."
                     : "Enable Phone audio in the Control tab to use this option.")
                    .font(AppFont.ui(size: 10))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 10) {
                    Text("Mirrored display").font(AppFont.ui(size: 12))
                    Spacer(minLength: 8)
                    Button {
                        Task { await store.loadDisplays() }
                    } label: {
                        HStack(spacing: 6) {
                            if store.isFetchingDisplays {
                                ProgressView().controlSize(.mini)
                            }
                            Text("Load displays")
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(store.isFetchingDisplays)
                    .accessibilityLabel("Load phone display list")

                    Picker("Mirrored display", selection: $scrcpyDisplayId) {
                        Text("Main").tag(0)
                        if scrcpyDisplayId != 0,
                           !store.availableDisplays.contains(where: { $0.id == scrcpyDisplayId }) {
                            Text("Saved · id \(scrcpyDisplayId)").tag(scrcpyDisplayId)
                        }
                        ForEach(store.availableDisplays.filter { $0.id != 0 }) { display in
                            Text(display.displayName).tag(display.id)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .frame(maxWidth: 185)
                    .lineLimit(1)
                    .monospacedDigit()
                    .disabled(store.virtualDisplayEnabled || store.cameraModeEnabled)
                }
                Text(displayConflictNote)
                    .font(AppFont.ui(size: 10))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 2)
        } label: {
            Text("More scrcpy Options")
                .font(AppFont.ui(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
        }
    }

    private var displayConflictNote: String {
        if store.virtualDisplayEnabled || store.cameraModeEnabled {
            return "Ignored while Virtual Display or camera mode is active."
        }
        if store.availableDisplays.isEmpty {
            return "Click Load displays to fetch from the phone. Main = scrcpy's default display."
        }
        return "Loaded \(store.availableDisplays.count) display\(store.availableDisplays.count == 1 ? "" : "s"). Main = scrcpy's default display."
    }

    private var timeLimitBinding: Binding<Int> {
        Binding(
            get: { scrcpyTimeLimitMinutes },
            set: { scrcpyTimeLimitMinutes = min(1440, max(0, $0)) }
        )
    }

    private var audioSourceBinding: Binding<String> {
        Binding(
            get: { scrcpyAudioSourceRaw },
            set: {
                guard let source = SessionConfig.AudioSource(rawValue: $0) else { return }
                scrcpyAudioSourceRaw = source.rawValue
            }
        )
    }
}
