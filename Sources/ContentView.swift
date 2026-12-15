import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject private var store: MirandroStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var panel: PanelTab = .control
    @State private var isDropTargeted = false
    @State private var showsBatteryHistory = false

    private enum PanelTab: String, CaseIterable, Identifiable {
        case control = "Control"
        case applications = "Apps"
        case files = "Files"
        case advanced = "Advanced"
        var id: String { rawValue }
    }

    var body: some View {
        ZStack {
            Color(red: 0.085, green: 0.090, blue: 0.098)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                header
                missingDependencySection
                Divider()
                telemetryStrip
                qualitySuggestionSection
                Divider()
                panelPicker
                Divider()
                panelContent

                if store.statusNotice != nil {
                    Divider()
                    statusStrip
                }

                Divider()
                footer
            }
            .sheet(isPresented: $store.isShowingRecoverySheet) {
                RecoveryWizardSheet()
                    .environmentObject(store)
            }
        }
        .frame(width: 416, height: 624)
        .overlay {
            if isDropTargeted { dropOverlay }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: isDropTargeted)
        .onDrop(of: [UTType.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers)
        }
        .monospacedDigit()
        .font(AppFont.ui(size: 12))
        .preferredColorScheme(.dark)
        .onAppear {
            store.startPolling()
            store.isMainWindowVisible = scenePhase != .background
        }
        .onChange(of: scenePhase) { _, phase in
            store.isMainWindowVisible = phase != .background
        }
        .sheet(isPresented: $store.isShowingPhonePINSheet) {
            PhonePINSheet()
                .environmentObject(store)
        }
        .alert(store.errorTitle, isPresented: $store.isShowingError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.errorMessage)
                .monospacedDigit()
        }
    }

    // MARK: - Always-visible header

    private var header: some View {
        HStack(alignment: .center, spacing: 9) {
            VStack(alignment: .leading, spacing: 2) {
                Text(store.deviceName)
                    .font(AppFont.ui(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                if let appName = store.activeLaunchedAppName, store.hasSession {
                    Text("App · \(appName)")
                        .font(AppFont.ui(size: 9.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .frame(maxWidth: 150, alignment: .leading)

            if store.hasSession, let batteryInfo = store.batteryInfo {
                batteryBadge(batteryInfo)
                    .buttonStyle(.plain)
                    .popover(isPresented: $showsBatteryHistory, arrowEdge: .bottom) {
                        BatteryHistoryPopoverView()
                    }
            }

            Spacer(minLength: 6)

            HStack(spacing: 5) {
                Circle()
                    .fill(headerStatus.color)
                    .frame(width: 6, height: 6)
                Text(headerStatus.label)
                    .font(AppFont.ui(size: 11, weight: .medium))
                    .foregroundStyle(headerStatus.color)
                    .lineLimit(1)
            }
            .fixedSize()
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 10)
        .frame(minHeight: 52)
    }

    private var headerStatus: (label: String, color: Color) {
        if store.isConnecting { return ("Connecting", AppPalette.amber) }
        if store.hasSession {
            let mode = store.liveViaUSB ? "USB" : store.liveMode.displayName
            return ("Live · \(mode)", AppPalette.emerald)
        }
        return ("Idle", AppPalette.secondaryLabel)
    }

    @ViewBuilder
    private var missingDependencySection: some View {
        if !store.missingDependencies.isEmpty {
            Divider()
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AppPalette.amber)
                    .padding(.top, 2)
                    .accessibilityLabel("Missing required tools")
                VStack(alignment: .leading, spacing: 3) {
                    Text("Missing \(store.missingDependencies.joined(separator: " and ")). Install via Homebrew:")
                        .font(AppFont.ui(size: 11, weight: .medium))
                        .foregroundStyle(AppPalette.amber)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("brew install scrcpy")
                        .font(AppFont.mono(size: 10.5, weight: .medium))
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                }
                Spacer(minLength: 6)
                Button("Re-check") {
                    store.refreshDependencies()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Check /opt/homebrew/bin and /usr/local/bin again")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(AppPalette.amber.opacity(0.08))
        }
    }

    private func batteryBadge(_ info: BatteryInfo) -> some View {
        Button {
            showsBatteryHistory = true
        } label: {
            HStack(spacing: 4) {
                Image(systemName: batterySymbolName(for: info.level))
                    .font(.system(size: 10.5, weight: .medium))
                if info.isPowered {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 8, weight: .semibold))
                }
                Text("\(info.level)% · \(Int(info.temperatureCelsius.rounded()))°C")
                    .font(AppFont.mono(size: 10.5, weight: .medium))
                    .monospacedDigit()
            }
            .foregroundStyle(batteryTint(info))
            .lineLimit(1)
            .fixedSize()
        }
        .help("Battery \(info.level)% · \(String(format: "%.1f", info.temperatureCelsius))°C\(info.isPowered ? " · plugged in" : ""). Click for battery history.")
        .accessibilityLabel("Battery \(info.level) percent, temperature \(Int(info.temperatureCelsius.rounded())) degrees Celsius\(info.isPowered ? ", plugged in" : ""). Click to open battery history.")
    }

    private func batterySymbolName(for level: Int) -> String {
        switch level {
        case 88...: return "battery.100"
        case 63...: return "battery.75"
        case 38...: return "battery.50"
        case 13...: return "battery.25"
        default: return "battery.0"
        }
    }

    private func batteryTint(_ info: BatteryInfo) -> Color {
        if (info.level <= 20 && !info.isCharging) || info.temperatureCelsius >= 40 {
            return AppPalette.amber
        }
        return AppPalette.secondaryLabel
    }

    // MARK: - Always-visible telemetry

    private var telemetryStrip: some View {
        HStack(spacing: 12) {
            metric(title: "FPS", value: fpsText)
                .frame(width: 42, alignment: .leading)
            HStack(alignment: .center, spacing: 5) {
                metric(title: "PING", value: pingText, color: pingColor)
                    .frame(width: 62, alignment: .leading)
                if let pathLabel = tailscalePathLabel {
                    Text(pathLabel.label)
                        .font(AppFont.ui(size: 9, weight: .semibold))
                        .tracking(0.4)
                        .foregroundStyle(pathLabel.color)
                        .lineLimit(1)
                        .fixedSize()
                        .help("Direct = direct connection to phone. Relay = via Tailscale relay server, ping is usually higher.")
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(resolutionText)
                        .font(AppFont.mono(size: 11, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if skippedFrames > 0 {
                        Text("+\(skippedFrames) skip")
                            .font(AppFont.mono(size: 9, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(AppPalette.amber)
                            .lineLimit(1)
                    }
                }

                HStack(spacing: 5) {
                    if !health.label.isEmpty {
                        Circle()
                            .fill(health.color)
                            .frame(width: 5, height: 5)
                        Text(health.label)
                            .font(AppFont.ui(size: 10.5, weight: .medium))
                            .foregroundStyle(health.color)
                            .lineLimit(1)
                    }
                    if store.mode == .tailscale,
                       store.tailscaleSnapshot?.backendRunning == false,
                       store.canOpenTailscaleApp {
                        Button("Open Tailscale") {
                            store.openTailscaleApp()
                        }
                        .font(AppFont.ui(size: 10, weight: .medium))
                        .buttonStyle(.borderless)
                        .controlSize(.mini)
                        .help("Open the Tailscale app on this Mac")
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            MirandroSparkline(values: store.fpsHistory, color: sparkColor)
                .frame(width: 68, height: 26)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func metric(title: String, value: String, color: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(AppFont.ui(size: 9, weight: .semibold))
                .tracking(0.4)
                .foregroundStyle(.tertiary)
            Text(value)
                .font(AppFont.mono(size: 15, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
    }

    private var fpsText: String {
        guard store.hasSession, let fps = store.telemetry.fps else { return "—" }
        return "\(fps)"
    }

    private var pingText: String {
        guard store.hasSession else { return "—" }
        if store.liveViaUSB { return "USB" }
        guard let latency = store.latency else { return "—" }
        return "\(Int(latency.rounded())) ms"
    }

    private var resolutionText: String {
        guard store.hasSession, let resolution = store.telemetry.resolution else { return "—" }
        return resolution.replacingOccurrences(of: "x", with: "×")
    }

    private var skippedFrames: Int {
        store.hasSession ? store.telemetry.skippedFrames : 0
    }

    private var pingColor: Color {
        guard store.hasSession, !store.liveViaUSB, let latency = store.latency else {
            return AppPalette.secondaryLabel
        }
        if latency >= 800 { return AppPalette.softRed }
        if latency >= 300 { return AppPalette.amber }
        return .primary
    }

    /// Direct/Relay only while a session is active; idle traffic has no
    /// CurAddr, so nothing is claimed then.
    private var tailscalePathLabel: (label: String, color: Color)? {
        guard store.hasSession, !store.liveViaUSB, store.liveMode == .tailscale,
              let isDirect = store.tailscaleIsDirect else {
            return nil
        }
        return isDirect
            ? ("Direct", AppPalette.emerald)
            : ("Relay", AppPalette.amber)
    }

    private var health: (label: String, color: Color) {
        guard store.hasSession else { return idleHealth }
        if store.liveViaUSB {
            if skippedFrames > 0 { return ("Dropping", AppPalette.amber) }
            if let fps = store.telemetry.fps, fps > 2 { return ("Smooth", AppPalette.emerald) }
            return ("Static screen", AppPalette.secondaryLabel)
        }
        guard let latency = store.latency else {
            if store.now.timeIntervalSince(store.liveSince) < 5 {
                return ("Static screen", AppPalette.secondaryLabel)
            }
            return ("Disconnected", AppPalette.softRed)
        }
        if latency >= 800 { return ("Disconnected", AppPalette.softRed) }
        if skippedFrames > 0 || latency >= 300 { return ("Dropping", AppPalette.amber) }
        if store.telemetry.fpsCounterStopped { return ("Static screen", AppPalette.secondaryLabel) }
        if let fps = store.telemetry.fps, fps > 2 { return ("Smooth", AppPalette.emerald) }
        return ("Static screen", AppPalette.secondaryLabel)
    }

    /// Idle state: the header already shows "Idle" once, so this row carries
    /// the phone-online hint instead — or stays blank when nothing is known.
    private var idleHealth: (label: String, color: Color) {
        guard store.mode == .tailscale, let snapshot = store.tailscaleSnapshot else {
            return ("", AppPalette.secondaryLabel)
        }
        if snapshot.backendRunning == false {
            return ("Tailscale on Mac is not running", AppPalette.amber)
        }
        switch snapshot.peerOnline {
        case true: return ("Phone online", AppPalette.emerald)
        case false: return ("Phone offline on Tailscale", AppPalette.amber)
        default: return ("", AppPalette.secondaryLabel)
        }
    }

    private var sparkColor: Color {
        switch health.label {
        case "Dropping": return AppPalette.amber
        case "Disconnected": return store.hasSession ? AppPalette.softRed : AppPalette.secondaryLabel
        case "Smooth": return AppPalette.emerald
        default: return AppPalette.secondaryLabel
        }
    }

    // MARK: - Tabs and status

    /// Slim amber strip in "Kontrol", directly under the telemetry. Shown at
    /// most once per session; never auto-applies anything.
    @ViewBuilder
    private var qualitySuggestionSection: some View {
        if panel == .control, let suggestion = store.qualitySuggestion {
            Divider()
            qualitySuggestionStrip(suggestion)
        }
    }

    private func qualitySuggestionStrip(_ suggestion: QualitySuggestion) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(AppPalette.amber)
                .accessibilityLabel("Connection struggling")
            Text(suggestion.message)
                .font(AppFont.ui(size: 11, weight: .medium))
                .foregroundStyle(AppPalette.amber)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 6)
            Button(qualityApplyTitle) {
                Task { await store.applyQualitySuggestion() }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(store.isWorking)
            .help("Lower quality by one step and restart the session")
            Button("Dismiss") {
                store.dismissQualitySuggestion()
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
            .disabled(store.isWorking)
            .help("Hide this suggestion for the current session")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var qualityApplyTitle: String {
        store.sessionRecording ? "Apply & restart (stops recording)" : "Apply & restart"
    }

    private var panelPicker: some View {
        Picker("Section", selection: $panel) {
            ForEach(PanelTab.allCases) { tab in
                Text(tab.rawValue).tag(tab)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .tint(Color(nsColor: .tertiaryLabelColor))
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var panelContent: some View {
        ScrollView {
            Group {
                switch panel {
                case .control:
                    ControlTabView()
                case .applications:
                    AppLauncherTabView()
                case .files:
                    PhoneFilesTabView()
                case .advanced:
                    AdvancedTabView()
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
        .frame(maxHeight: .infinity)
    }

    private var statusStrip: some View {
        HStack(spacing: 6) {
            if store.isTransferring || store.isCapturingScreenshot {
                ProgressView().controlSize(.mini)
            }
            Text(store.statusNotice ?? "")
                .font(AppFont.ui(size: 10.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(statusNoticeColor)
                .lineLimit(2)
                .truncationMode(.middle)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    private var statusNoticeColor: Color {
        if store.statusIsError { return AppPalette.softRed }
        if store.statusIsWarning { return AppPalette.amber }
        return AppPalette.secondaryLabel
    }

    // MARK: - Sticky footer

    private var footer: some View {
        HStack(spacing: 7) {
            Button {
                Task { await store.screenshot() }
            } label: {
                ZStack {
                    Image(systemName: "camera")
                        .opacity(store.isCapturingScreenshot ? 0 : 1)
                    if store.isCapturingScreenshot {
                        ProgressView().controlSize(.mini)
                    }
                }
                .frame(width: 18, height: 16)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(store.isCapturingScreenshot)
            .help("Phone screenshot")
            .accessibilityLabel("Phone screenshot")

            Button {
                Task { await store.toggleRecording() }
            } label: {
                HStack(spacing: 5) {
                    Circle()
                        .fill(AppPalette.softRed)
                        .frame(width: 6, height: 6)
                    Text(store.recordButtonTitle)
                        .font(AppFont.mono(size: 10.5, weight: .medium))
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(store.isWorking)
            .help(
                store.hasSession
                    ? (store.sessionRecording ? "Stop recording" : "Start recording active session")
                    : "Auto-record when mirroring starts"
            )
            .accessibilityLabel(store.sessionRecording ? "Stop recording" : "Start recording")

            if store.hasSession {
                Button {
                    Task {
                        await store.restartSession(
                            recording: store.sessionRecording,
                            errorTitle: "Failed to Restart Session",
                            preserveLaunchedApp: store.activeLaunchedAppName != nil
                        )
                    }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(store.isWorking)
                .help("Restart session")
                .accessibilityLabel("Restart session")
            }

            Spacer(minLength: 3)

            Button {
                Task {
                    if store.hasSession {
                        await store.stopMirror()
                    } else {
                        await store.startMirror()
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    if store.isConnecting { ProgressView().controlSize(.small) }
                    Text(store.primaryButtonTitle)
                        .font(AppFont.ui(size: 12, weight: .semibold))
                }
                .frame(minWidth: 118)
            }
            .buttonStyle(.borderedProminent)
            .tint(store.hasSession ? AppPalette.softRed : AppPalette.emerald)
            .buttonBorderShape(.roundedRectangle(radius: 7))
            .controlSize(.large)
            .keyboardShortcut(.return, modifiers: [])
            .disabled(store.isWorking)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    // MARK: - Drag and drop

    private var dropOverlay: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.black.opacity(0.55))
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(
                    Color.white.opacity(0.38),
                    style: StrokeStyle(lineWidth: 1, dash: [5, 4])
                )
            VStack(spacing: 6) {
                Image(systemName: "arrow.down.circle")
                    .font(.system(size: 17))
                    .foregroundStyle(.secondary)
                Text("Drop to send to Downloads / install APK")
                    .font(AppFont.ui(size: 11.5, weight: .medium))
            }
        }
        .padding(10)
        .allowsHitTesting(false)
        .transition(.opacity)
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        let fileProviders = providers.filter {
            $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
        }
        guard !fileProviders.isEmpty else { return false }
        guard !store.isTransferring else {
            store.showStatus("Another transfer is already in progress…", isError: true)
            return true
        }

        Task {
            var urls: [URL] = []
            for provider in fileProviders {
                if let url = await loadFileURL(from: provider), !urls.contains(url) {
                    urls.append(url)
                }
            }
            await store.transferFiles(urls: urls)
        }
        return true
    }

    private func loadFileURL(from provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                let url: URL?
                if let value = item as? URL {
                    url = value
                } else if let value = item as? NSURL {
                    url = value as URL
                } else if let value = item as? Data {
                    url = URL(dataRepresentation: value, relativeTo: nil)
                } else {
                    url = nil
                }
                continuation.resume(returning: url)
            }
        }
    }
}
