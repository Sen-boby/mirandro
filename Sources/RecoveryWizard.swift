import SwiftUI

// MARK: - Steps

enum RecoveryStep: Int, CaseIterable, Identifiable, Sendable {
    case cable
    case unlock
    case tcpip
    case tailscale
    case finish

    var id: Int { rawValue }

    var number: Int { rawValue + 1 }

    /// Steps 1 and 3 are required; a failure stops the whole flow. Steps 2 and
    /// 4 may be skipped, either automatically (no saved PIN) or by the user.
    var isOptional: Bool {
        self == .unlock || self == .tailscale
    }

    var title: String {
        switch self {
        case .cable: return "Plug in USB cable"
        case .unlock: return "Unlock phone"
        case .tcpip: return "Enable TCP/IP"
        case .tailscale: return "Check Tailscale"
        case .finish: return "Done"
        }
    }

    var runningLabel: String {
        switch self {
        case .cable: return "Waiting for USB cable…"
        case .unlock: return "Unlocking…"
        case .tcpip: return "Enabling TCP/IP…"
        case .tailscale: return "Checking Tailscale…"
        case .finish: return "Finishing…"
        }
    }
}

enum RecoveryStepState: Equatable, Sendable {
    case pending
    case running
    case done(String)
    case failed(String)
    case skipped(String)

    var isPending: Bool {
        if case .pending = self { return true }
        return false
    }

    var isRunning: Bool {
        if case .running = self { return true }
        return false
    }

    var isFailure: Bool {
        if case .failed = self { return true }
        return false
    }

    var isSkipped: Bool {
        if case .skipped = self { return true }
        return false
    }
}

private enum RecoveryStepOutcome {
    case success(String)
    case skipped(String)
    case failure(String)
}

// MARK: - Model

/// Owns the recovery checklist. Every adb call is bounded by the engine's
/// timeouts, closing the sheet cancels the in-flight step, and scrcpy is never
/// stopped or started from here.
@MainActor
final class RecoveryWizardModel: ObservableObject {
    @Published private(set) var states: [RecoveryStep: RecoveryStepState] = [:]
    @Published private(set) var isRunning = false
    @Published private(set) var runningDetail: String?
    @Published private(set) var usbSerial: String?

    private var runTask: Task<Void, Never>?
    private var generation = 0
    private var didStart = false
    private var skipRequestedStep: RecoveryStep?

    private static let cableTimeoutSeconds: TimeInterval = 60
    private static let tailscaleRetrySeconds: TimeInterval = 30
    private static let manualSkipMessage = "Skipped — skipped manually."

    init() {
        resetAll()
    }

    func state(for step: RecoveryStep) -> RecoveryStepState {
        states[step] ?? .pending
    }

    var isFinished: Bool {
        if case .done = state(for: .finish) { return true }
        return false
    }

    // MARK: Lifecycle

    /// Starts once when the sheet appears. Reopening the sheet starts over.
    func startIfNeeded(store: MirandroStore) {
        guard !didStart else { return }
        didStart = true
        store.beginRecoveryWizard()
        resetAll()
        usbSerial = nil
        startRun(from: .cable, store: store)
    }

    /// Cancels the current step and any pending retry. No process is killed and
    /// an existing scrcpy session is untouched.
    func cancel() {
        generation += 1
        runTask?.cancel()
        runTask = nil
        isRunning = false
        runningDetail = nil
        skipRequestedStep = nil
        didStart = false

        if let running = RecoveryStep.allCases.first(where: { state(for: $0).isRunning }) {
            states[running] = .pending
        }
    }

    func retry(step: RecoveryStep, store: MirandroStore) {
        guard state(for: step).isFailure else { return }

        for later in RecoveryStep.allCases where later.rawValue >= step.rawValue {
            states[later] = .pending
        }
        if step == .cable {
            usbSerial = nil
        }
        runningDetail = nil
        startRun(from: step, store: store)
    }

    func skip(step: RecoveryStep, store: MirandroStore) {
        guard step.isOptional else { return }

        switch state(for: step) {
        case .running:
            // Cooperative: polling steps notice this between bounded adb calls,
            // so no second adb command runs while the current one finishes.
            skipRequestedStep = step
        case .failed:
            states[step] = .skipped(Self.manualSkipMessage)
            if let next = next(after: step) {
                startRun(from: next, store: store)
            }
        case .pending, .done, .skipped:
            break
        }
    }

    // MARK: Flow

    private func startRun(from start: RecoveryStep, store: MirandroStore) {
        runTask?.cancel()
        generation += 1
        let runGeneration = generation
        skipRequestedStep = nil
        isRunning = true
        runningDetail = nil

        runTask = Task { [weak self] in
            await self?.run(from: start, store: store, generation: runGeneration)
        }
    }

    private func run(from start: RecoveryStep, store: MirandroStore, generation runGeneration: Int) async {
        defer {
            if runGeneration == generation {
                isRunning = false
                runningDetail = nil
                runTask = nil
            }
        }

        var step: RecoveryStep? = start
        while let current = step {
            guard !Task.isCancelled, runGeneration == generation else { return }

            states[current] = .running
            runningDetail = nil

            let outcome = await execute(current, store: store, generation: runGeneration)
            guard !Task.isCancelled, runGeneration == generation else { return }

            if skipRequestedStep == current {
                skipRequestedStep = nil
                states[current] = .skipped(Self.manualSkipMessage)
                step = next(after: current)
                continue
            }

            switch outcome {
            case .success(let message):
                states[current] = .done(message)
                step = next(after: current)
            case .skipped(let message):
                states[current] = .skipped(message)
                step = next(after: current)
            case .failure(let message):
                states[current] = .failed(message)
                return
            }
        }
    }

    private func execute(
        _ step: RecoveryStep,
        store: MirandroStore,
        generation runGeneration: Int
    ) async -> RecoveryStepOutcome {
        switch step {
        case .cable:
            return await waitForCable(store: store, generation: runGeneration)
        case .unlock:
            return await unlockPhone(store: store)
        case .tcpip:
            return await enableTcpip(store: store)
        case .tailscale:
            return await checkTailscale(store: store, generation: runGeneration)
        case .finish:
            if case .done = state(for: .tailscale) {
                store.connectionModeRaw = ConnectionMode.tailscale.rawValue
                return .success("Connection mode: Tailscale.")
            } else {
                store.connectionModeRaw = ConnectionMode.wifiIP.rawValue
                return .success("Connection mode: USB / Wi-Fi.")
            }
        }
    }

    private func waitForCable(store: MirandroStore, generation runGeneration: Int) async -> RecoveryStepOutcome {
        guard MirandroEngine.resolveBinary("adb") != nil else {
            return .failure("`adb` was not found.")
        }

        let started = Date()
        let deadline = started.addingTimeInterval(Self.cableTimeoutSeconds)

        repeat {
            guard !Task.isCancelled, runGeneration == generation else {
                return .failure("Cancelled.")
            }
            if skipRequestedStep == .cable {
                return .skipped(Self.manualSkipMessage)
            }

            let devices = await MirandroEngine.listAdbDevices()
            let usbDevices = devices.filter { $0.isUSB && $0.state == .device }
            let preferred = store.preferredSerialOverride
                .trimmingCharacters(in: .whitespacesAndNewlines)

            if let device = usbDevices.first(where: { $0.serial == preferred }) ?? usbDevices.first {
                usbSerial = device.serial
                return .success("Cable detected: \(device.serial).")
            }

            let elapsed = min(Int(Date().timeIntervalSince(started)), Int(Self.cableTimeoutSeconds))
            runningDetail = "Waiting for USB cable… \(elapsed)/\(Int(Self.cableTimeoutSeconds)) s"

            guard Date() < deadline else { break }
            try? await Task.sleep(for: .milliseconds(1_000))
        } while true

        return .failure("USB cable not detected.")
    }

    private func unlockPhone(store: MirandroStore) async -> RecoveryStepOutcome {
        guard let serial = usbSerial else {
            return .failure("USB cable not detected yet.")
        }

        // Reuses the exact same Keychain, LocalAuthentication, lock probe, and
        // PIN entry path as the "Unlock Phone" button.
        let outcome = await store.unlockPhoneWithSavedPIN(
            preferredSerial: serial,
            promptForPINSheet: false,
            announceStatus: false
        )

        switch outcome {
        case .unlocked(let message):
            return .success(message)
        case .pinMissing:
            return .skipped("Skipped — no PIN saved")
        case .cancelled:
            return .failure("Mac authentication cancelled.")
        case .failed(let message):
            return .failure(message)
        }
    }

    private func enableTcpip(store: MirandroStore) async -> RecoveryStepOutcome {
        // `adb tcpip` restarts adbd and would drop a live scrcpy transport. The
        // wizard never stops a session behind the user's back. Check the
        // persisted PID too, in case a reconnect launch just finished.
        let persistedSession = await MirandroEngine.activeSession()
        if store.hasSession || persistedSession != nil {
            return .failure(
                "A mirror session is currently running. Stop mirroring first so TCP/IP does not drop the display."
            )
        }
        guard let serial = usbSerial else {
            return .failure("USB cable not detected yet.")
        }

        let result = await MirandroEngine.enableTcpipMode(serial: serial)
        guard result.succeeded else {
            return .failure(result.message)
        }

        if let wifiIPv4 = result.wifiIPv4 {
            if store.wifiAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                store.wifiAddress = "\(wifiIPv4):5555"
            }
            return .success("TCP/IP 5555 enabled. Wi-Fi IP: \(wifiIPv4).")
        }
        return .success("TCP/IP 5555 enabled. Wi-Fi IP not detected.")
    }

    private func checkTailscale(store: MirandroStore, generation runGeneration: Int) async -> RecoveryStepOutcome {
        let trimmed = store.tailscaleAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .skipped("Skipped — Tailscale address not configured.")
        }
        do {
            _ = try MirandroEngine.normalizeAddress(trimmed)
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            return .failure(message)
        }

        let started = Date()
        let deadline = started.addingTimeInterval(Self.tailscaleRetrySeconds)
        var lastMessage = ""

        repeat {
            guard !Task.isCancelled, runGeneration == generation else {
                return .failure("Cancelled.")
            }
            if skipRequestedStep == .tailscale {
                return .skipped(Self.manualSkipMessage)
            }

            let elapsed = min(Int(Date().timeIntervalSince(started)), Int(Self.tailscaleRetrySeconds))
            runningDetail = elapsed > 0
                ? "Checking Tailscale… \(elapsed)/\(Int(Self.tailscaleRetrySeconds)) s"
                : "Checking Tailscale…"

            let result = await MirandroEngine.connectTailscaleOnce(address: trimmed)
            if result.succeeded {
                return .success(result.message)
            }
            lastMessage = result.message

            guard Date() < deadline else { break }
            try? await Task.sleep(for: .milliseconds(1_200))
        } while Date() < deadline

        return .failure(lastMessage.isEmpty ? "Tailscale could not reach the phone." : lastMessage)
    }

    // MARK: Helpers

    private func next(after step: RecoveryStep) -> RecoveryStep? {
        RecoveryStep(rawValue: step.rawValue + 1)
    }

    private func resetAll() {
        for step in RecoveryStep.allCases {
            states[step] = .pending
        }
        runningDetail = nil
        skipRequestedStep = nil
    }
}

// MARK: - Sheet

struct RecoveryWizardSheet: View {
    @EnvironmentObject private var store: MirandroStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = RecoveryWizardModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(RecoveryStep.allCases) { step in
                        stepRow(step)
                        if step != RecoveryStep.allCases.last {
                            Divider()
                        }
                    }
                }
                .padding(.horizontal, 18)
            }
            .frame(maxHeight: 340)

            Divider()
            footer
        }
        .frame(width: 430)
        .background(Color(red: 0.085, green: 0.090, blue: 0.098))
        .preferredColorScheme(.dark)
        .monospacedDigit()
        .onAppear { model.startIfNeeded(store: store) }
        .onDisappear { model.cancel() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text("Recovery")
                    .font(AppFont.ui(size: 16, weight: .semibold))
                Spacer(minLength: 8)
                if model.isRunning {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel("Recovery in progress")
                }
            }

            Text("After phone reboot: plug in USB, unlock, enable TCP/IP, then check wireless access.")
                .font(AppFont.ui(size: 10.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if store.hasSession {
                Text("Mirroring is currently active and will not be stopped. Stop mirroring before the TCP/IP step.")
                    .font(AppFont.ui(size: 10))
                    .foregroundStyle(AppPalette.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(18)
    }

    private func stepRow(_ step: RecoveryStep) -> some View {
        let state = model.state(for: step)
        return HStack(alignment: .top, spacing: 10) {
            indicator(for: state)
                .frame(width: 18, height: 18)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 3) {
                Text("\(step.number). \(step.title)")
                    .font(AppFont.ui(size: 12.5, weight: state.isRunning ? .medium : .regular))
                    .foregroundStyle(state.isPending ? AppPalette.secondaryLabel : .primary)
                Text(statusLine(for: step, state: state))
                    .font(AppFont.ui(size: 10.5))
                    .foregroundStyle(statusColor(for: state))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }

            Spacer(minLength: 8)

            actions(for: step, state: state)
        }
        .padding(.vertical, 9)
    }

    @ViewBuilder
    private func indicator(for state: RecoveryStepState) -> some View {
        switch state {
        case .pending:
            Circle()
                .strokeBorder(Color(nsColor: .tertiaryLabelColor), lineWidth: 1.2)
                .frame(width: 12, height: 12)
        case .running:
            ProgressView()
                .controlSize(.mini)
        case .done:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(AppPalette.emerald)
        case .failed:
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(AppPalette.softRed)
        case .skipped:
            Image(systemName: "minus.circle")
                .foregroundStyle(AppPalette.secondaryLabel)
        }
    }

    private func statusLine(for step: RecoveryStep, state: RecoveryStepState) -> String {
        switch state {
        case .pending:
            return "Waiting"
        case .running:
            return model.runningDetail ?? step.runningLabel
        case .done(let message), .failed(let message), .skipped(let message):
            return message
        }
    }

    private func statusColor(for state: RecoveryStepState) -> Color {
        switch state {
        case .pending:
            return AppPalette.secondaryLabel
        case .running:
            return .secondary
        case .done:
            return AppPalette.emerald
        case .failed:
            return AppPalette.softRed
        case .skipped:
            return AppPalette.amber
        }
    }

    @ViewBuilder
    private func actions(for step: RecoveryStep, state: RecoveryStepState) -> some View {
        HStack(spacing: 6) {
            if state.isFailure {
                Button("Retry") {
                    model.retry(step: step, store: store)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Run this step again")

                if step.isOptional {
                    Button("Skip") {
                        model.skip(step: step, store: store)
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                    .help("Skip this optional step")
                }
            } else if state.isRunning && step.isOptional {
                Button("Skip") {
                    model.skip(step: step, store: store)
                }
                .buttonStyle(.borderless)
                .controlSize(.small)
                .help("Skip this optional step after the current command finishes")
            }
        }
        .fixedSize()
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.isFinished {
                if model.state(for: .tailscale).isSkipped {
                    Text("TCP/IP is ready. You can connect over USB or Wi-Fi.")
                        .font(AppFont.ui(size: 12, weight: .medium))
                        .foregroundStyle(AppPalette.emerald)
                } else {
                    Text("You can safely unplug the USB cable.")
                        .font(AppFont.ui(size: 12, weight: .medium))
                        .foregroundStyle(AppPalette.emerald)
                }

                HStack(spacing: 8) {
                    Button("Close") { close() }
                        .buttonStyle(.bordered)
                        .controlSize(.regular)

                    Spacer(minLength: 8)

                    Button {
                        startMirror()
                    } label: {
                        HStack(spacing: 6) {
                            if store.isWorking { ProgressView().controlSize(.mini) }
                            Text("Start Mirror")
                                .font(AppFont.ui(size: 12, weight: .semibold))
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AppPalette.emerald)
                    .buttonBorderShape(.roundedRectangle(radius: 7))
                    .disabled(store.isWorking || store.hasSession)
                }
            } else {
                HStack(spacing: 8) {
                    Text(model.isRunning ? "Running…" : "Ready to retry failed steps.")
                        .font(AppFont.ui(size: 10.5))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Button("Close") { close() }
                        .buttonStyle(.bordered)
                }
            }
        }
        .padding(18)
    }

    private func close() {
        model.cancel()
        dismiss()
    }

    private func startMirror() {
        model.cancel()
        dismiss()
        Task { await store.startMirror() }
    }
}
