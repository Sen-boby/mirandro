import AppKit
import SwiftUI

struct MenuBarView: View {
    @EnvironmentObject private var store: MirandroStore
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Group {
            Text(store.deviceName)
                .font(.headline)

            Text(sessionStatus)
                .monospacedDigit()

            if store.hasSession, let battery = store.batteryInfo {
                Text("Battery \(battery.level)% · Temp \(Int(battery.temperatureCelsius.rounded()))°C")
                    .monospacedDigit()
            }

            if store.hasSession {
                Text(telemetryStatus)
                    .monospacedDigit()
                Text(networkStatus)
                    .monospacedDigit()
            }

            if let status = store.statusNotice {
                Text(status)
                    .lineLimit(2)
            }

            Divider()

            hotkeyButton(store.hasSession ? "Stop" : "Start Mirror", hotkey: .mirror) {
                Task {
                    if store.hasSession {
                        await store.stopMirror()
                    } else {
                        await store.startMirror()
                    }
                }
            }
            .disabled(store.isWorking)

            hotkeyButton("Phone Screenshot", hotkey: .screenshot) {
                Task { await store.screenshot() }
            }
            .disabled(!store.hasSession || store.isCapturingScreenshot || store.isWorking)

            hotkeyButton(recordMenuTitle, hotkey: .record) {
                Task { await store.toggleRecording() }
            }
            .disabled(store.isWorking)

            Menu("Open App") {
                if store.savedApps.isEmpty {
                    Text("No saved apps")
                } else {
                    ForEach(store.savedApps) { shortcut in
                        Button(shortcut.name) {
                            Task { await store.openSavedApp(package: shortcut.packageName, shortcutID: shortcut.id) }
                        }
                    }
                }
            }
            .disabled(store.isWorking)

            Divider()

            Button("Recovery") {
                showMainWindow()
                store.isShowingRecoverySheet = true
            }
            .disabled(store.isWorking)

            Button("Open Log") {
                store.openLog()
            }

            Button("Open Mirandro") {
                showMainWindow()
            }

            Divider()

            Button("Quit") {
                store.quitLauncher()
            }
        }
    }

    private func hotkeyButton(
        _ title: String,
        hotkey: HotkeyAction,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer(minLength: 24)
                Text((store.hotkeyCombos[hotkey] ?? hotkey.defaultCombo).displayString)
                    .font(AppFont.mono(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func showMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        openWindow(id: "main")
    }

    private var recordMenuTitle: String {
        if store.sessionRecording { return "Stop Recording" }
        return store.recordOnNextLaunch ? "Cancel Auto-Record" : "Record"
    }

    private var sessionStatus: String {
        guard store.hasSession else {
            if store.isConnecting { return "Connecting…" }
            return store.recordOnNextLaunch ? "Idle · ready to record" : "Idle"
        }
        let mode = store.liveViaUSB ? "USB" : store.liveMode.displayName
        let app = store.activeLaunchedAppName.map { " · \($0)" } ?? ""
        let recording = store.sessionRecording ? " · Recording" : ""
        return "Live · \(mode)\(app)\(recording)"
    }

    private var telemetryStatus: String {
        let fps = store.telemetry.fps.map(String.init) ?? "—"
        let skip = store.telemetry.skippedFrames > 0 ? " · +\(store.telemetry.skippedFrames) skip" : ""
        return "FPS \(fps)\(skip)"
    }

    private var networkStatus: String {
        if store.liveViaUSB { return "USB connection" }
        guard let latency = store.latency else { return "Ping —" }
        return "Ping \(Int(latency.rounded())) ms"
    }
}
