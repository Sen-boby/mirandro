import SwiftUI

struct ControlTabView: View {
    @EnvironmentObject private var store: MirandroStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isEditingTailscale = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            MirandroSection("Connection") {
                connectionControls
                if store.shouldShowDevicePicker {
                    deviceControls
                }
            }

            HStack(spacing: 8) {
                Button {
                    store.isShowingRecoverySheet = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                        Text("Recovery")
                            .font(AppFont.ui(size: 11.5, weight: .medium))
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Post-reboot guide: plug USB → unlock → TCP/IP → wireless")
                .accessibilityLabel("Open post-reboot recovery guide")

                Text("After phone reboot")
                    .font(AppFont.ui(size: 10))
                    .foregroundStyle(.secondary)

                Spacer(minLength: 0)
            }

            Divider()

            MirandroSection("Quality") {
                qualityControls
            }

            Divider()

            MirandroSection("Display & Audio") {
                VStack(alignment: .leading, spacing: 9) {
                    MirandroToggleRow(
                        "Turn phone screen off",
                        isOn: screenOffBinding,
                        note: store.cameraModeEnabled ? "Automatically disabled while camera mode is active." : nil,
                        disabled: store.cameraModeEnabled
                    )
                    MirandroToggleRow("Stay awake", isOn: store.binding(\.stayAwake))
                    MirandroToggleRow("Phone audio", isOn: store.binding(\.audioEnabled))
                }
            }

            Divider()

            MirandroSection("Quick Actions") {
                VStack(alignment: .leading, spacing: 10) {
                    keyActionRow
                    unlockButton
                }
            }
        }
        .task { await store.refreshDevices() }
    }

    private var connectionControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Connection mode", selection: modeBinding) {
                ForEach(ConnectionMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .tint(Color(nsColor: .tertiaryLabelColor))

            if store.mode == .tailscale {
                tailscaleEditor
            } else {
                wifiEditor
            }

            HStack {
                Button {
                    Task { await store.enableTcpip() }
                } label: {
                    HStack(spacing: 6) {
                        if store.isEnablingTcpip {
                            ProgressView().controlSize(.mini)
                        }
                        Text("Enable TCP/IP")
                            .font(AppFont.ui(size: 11.5, weight: .medium))
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(store.isEnablingTcpip)
                .help("Enable adb tcpip 5555 over USB cable for wireless mirroring")
                Spacer(minLength: 0)
            }
        }
    }

    private var deviceControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text("Active device")
                    .font(AppFont.ui(size: 11.5))
                Spacer(minLength: 8)
                Picker("Active device", selection: preferredDeviceBinding) {
                    Text("Auto").tag("")
                    ForEach(store.activeDevices) { device in
                        Text(device.displayLabel).tag(device.serial)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .frame(maxWidth: 245)
                .lineLimit(1)
                .truncationMode(.middle)
            }

            HStack(spacing: 8) {
                Button {
                    Task { await store.cleanupOfflineDevices() }
                } label: {
                    if store.isCleaningOffline {
                        ProgressView().controlSize(.mini)
                    } else {
                        Text("Clean Offline (\(store.offlineNetworkDevices.count))")
                            .monospacedDigit()
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(store.isCleaningOffline || store.offlineNetworkDevices.isEmpty)

                Button {
                    Task { await store.refreshDevices() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .controlSize(.small)
                .disabled(store.isLoadingDevices)
                .help("Reload device list")
                .accessibilityLabel("Reload device list")
                Spacer(minLength: 0)
            }
        }
        .padding(.top, 2)
    }

    private var tailscaleEditor: some View {
        let trimmed = store.tailscaleAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        return VStack(alignment: .leading, spacing: 8) {
            if trimmed.isEmpty || isEditingTailscale {
                HStack(spacing: 6) {
                    TextField("100.x.x.x:5555", text: store.binding(\.tailscaleAddress))
                        .textFieldStyle(.roundedBorder)
                        .font(AppFont.mono(size: 12))
                        .monospacedDigit()
                    if !trimmed.isEmpty {
                        Button("Clear") {
                            store.tailscaleAddress = ""
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        Button("Done") {
                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) {
                                isEditingTailscale = false
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
                Text("Optional: enter your phone's Tailscale IP for remote access. Port :5555 is added automatically.")
                    .font(AppFont.ui(size: 10))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Tailscale address")
                            .font(AppFont.ui(size: 10))
                            .foregroundStyle(.secondary)
                        Text(store.tailscaleAddress)
                            .font(AppFont.mono(size: 12))
                            .monospacedDigit()
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                    }
                    Spacer(minLength: 8)
                    Button("Edit") {
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) {
                            isEditingTailscale = true
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .fixedSize()
                }
            }
        }
    }

    private var wifiEditor: some View {
        let usbDevice = store.activeDevices.first(where: \.isUSB)
        return VStack(alignment: .leading, spacing: 6) {
            if let usbDevice {
                HStack(spacing: 5) {
                    Circle()
                        .fill(AppPalette.emerald)
                        .frame(width: 6, height: 6)
                    Text("USB ready: \(usbDevice.model ?? usbDevice.serial)")
                        .font(AppFont.ui(size: 10.5, weight: .medium))
                        .foregroundStyle(AppPalette.emerald)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            HStack(spacing: 6) {
                TextField(
                    "192.168.x.x:5555 (optional if USB connected)",
                    text: store.binding(\.wifiAddress)
                )
                .textFieldStyle(.roundedBorder)
                .font(AppFont.mono(size: 12))
                .monospacedDigit()
                if !store.wifiAddress.isEmpty {
                    Button("Clear") {
                        store.wifiAddress = ""
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            Text("USB devices are auto-detected. For Wi-Fi, port :5555 is added automatically if omitted.")
                .font(AppFont.ui(size: 10))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var qualityControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Quality preset", selection: presetBinding) {
                ForEach(SessionConfig.QualityPreset.allCases) { preset in
                    Text(preset.displayName).tag(preset)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .tint(Color(nsColor: .tertiaryLabelColor))
            Text(store.presetSummary)
                .font(AppFont.mono(size: 10.5))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }

    private var keyActionRow: some View {
        HStack(spacing: 2) {
            keyButton(.back, systemImage: "chevron.backward")
            iconDivider
            keyButton(.home, systemImage: "house")
            iconDivider
            keyButton(.recents, systemImage: "square.on.square")
            iconDivider
            keyButton(.volumeDown, systemImage: "speaker.minus")
            iconDivider
            keyButton(.volumeUp, systemImage: "speaker.plus")
            iconDivider
            keyButton(.power, systemImage: "power")
            Spacer(minLength: 0)
        }
    }

    private var unlockButton: some View {
        Button {
            Task { await store.unlockPhone() }
        } label: {
            HStack(spacing: 6) {
                ZStack {
                    Image(systemName: "lock.open")
                        .opacity(store.isUnlockingPhone ? 0 : 1)
                    if store.isUnlockingPhone {
                        ProgressView().controlSize(.mini)
                    }
                }
                .frame(width: 14, height: 14)
                Text("Unlock Phone")
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .disabled(store.isUnlockingPhone || store.isWorking)
        .help("Unlock phone using the Keychain PIN after Touch ID or Mac password")
        .accessibilityLabel("Unlock Phone")
    }

    private var iconDivider: some View {
        Rectangle()
            .fill(Color(nsColor: .separatorColor).opacity(0.85))
            .frame(width: 1, height: 14)
    }

    private func keyButton(_ action: DeviceKeyAction, systemImage: String) -> some View {
        Button {
            Task { await store.sendKey(action) }
        } label: {
            ZStack {
                Image(systemName: systemImage)
                    .font(.system(size: 12, weight: .medium))
                    .opacity(store.pendingKeyAction == action ? 0 : 1)
                if store.pendingKeyAction == action {
                    ProgressView().controlSize(.mini)
                }
            }
            .frame(width: 28, height: 20)
        }
        .buttonStyle(.borderless)
        .controlSize(.small)
        .foregroundStyle(AppPalette.secondaryLabel)
        .help(action.displayName)
        .accessibilityLabel(action.displayName)
        .disabled(store.pendingKeyAction != nil)
    }

    private var modeBinding: Binding<ConnectionMode> {
        Binding(
            get: { store.mode },
            set: { store.connectionModeRaw = $0.rawValue }
        )
    }

    private var presetBinding: Binding<SessionConfig.QualityPreset> {
        Binding(
            get: { store.preset },
            set: { store.qualityPresetRaw = $0.rawValue }
        )
    }

    private var preferredDeviceBinding: Binding<String> {
        Binding(
            get: {
                store.activeDevices.contains(where: { $0.serial == store.preferredSerialOverride })
                    ? store.preferredSerialOverride
                    : ""
            },
            set: { store.preferredSerialOverride = $0 }
        )
    }

    private var screenOffBinding: Binding<Bool> {
        Binding(
            get: { store.cameraModeEnabled ? false : store.turnScreenOff },
            set: { store.turnScreenOff = $0 }
        )
    }
}
