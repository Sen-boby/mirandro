import SwiftUI

struct AppLauncherTabView: View {
    @EnvironmentObject private var store: MirandroStore
    @State private var editorShortcut: AppShortcut?
    @State private var deletionCandidate: AppShortcut?
    @State private var showsInstalledApps = false

    private var shortcuts: [AppShortcut] { store.savedApps }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Saved apps")
                        .font(AppFont.ui(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text("Opened in a single Virtual Display session")
                        .font(AppFont.ui(size: 10))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                HStack(spacing: 6) {
                    Button {
                        showsInstalledApps = true
                    } label: {
                        Label("Installed apps…", systemImage: "square.grid.2x2")
                            .lineLimit(1)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(store.isFetchingApps)
                    .help("Manage third-party apps installed on the phone")
                    .accessibilityLabel("Installed apps")

                    Button {
                        editorShortcut = AppShortcut(name: "", packageName: "")
                    } label: {
                        Label("Add", systemImage: "plus")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityLabel("Add App")
                }
            }

            if shortcuts.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("No saved apps yet.")
                        .font(AppFont.ui(size: 12, weight: .medium))
                    Text("Click Add, then use Load from phone to fill in the app name and package without memorizing package IDs.")
                        .font(AppFont.ui(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Add App") {
                        editorShortcut = AppShortcut(name: "", packageName: "")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 12)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(shortcuts.enumerated()), id: \.element.id) { index, shortcut in
                        if index > 0 { Divider().padding(.vertical, 4) }
                        shortcutRow(shortcut)
                    }
                }
            }

            Divider()

            Text("Opening an app cleanly replaces the active session with a single Virtual Display to save wireless bandwidth.")
                .font(AppFont.ui(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .sheet(item: $editorShortcut) { shortcut in
            AppShortcutEditorView(shortcut: shortcut) { saved in
                save(saved)
                editorShortcut = nil
            }
            .environmentObject(store)
        }
        .sheet(isPresented: $showsInstalledApps) {
            InstalledAppsManagerSheet()
                .environmentObject(store)
        }
        .confirmationDialog(
            deletionCandidate.map { "Remove \($0.name)?" } ?? "Remove app?",
            isPresented: deletionPresented,
            titleVisibility: .visible
        ) {
            Button("Remove", role: .destructive) {
                if let deletionCandidate { delete(deletionCandidate) }
                deletionCandidate = nil
            }
            Button("Cancel", role: .cancel) { deletionCandidate = nil }
        } message: {
            Text("This shortcut will be removed from Mirandro. The app on your phone will not be uninstalled.")
        }
    }

    private func shortcutRow(_ shortcut: AppShortcut) -> some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(shortcut.name)
                        .font(AppFont.ui(size: 12, weight: .medium))
                        .lineLimit(1)
                    if let profile = shortcut.profile, !profile.chipSummary.isEmpty {
                        Text(profile.chipSummary)
                            .font(AppFont.mono(size: 9))
                            .monospacedDigit()
                            .foregroundStyle(AppPalette.emerald)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .overlay {
                                RoundedRectangle(cornerRadius: 4)
                                    .stroke(AppPalette.emerald.opacity(0.5), lineWidth: 1)
                            }
                            .help("Custom profile: \(profile.chipSummary)")
                    } else if !shortcut.displaySpec.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(shortcut.displaySpec)
                            .font(AppFont.mono(size: 9))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .overlay {
                                RoundedRectangle(cornerRadius: 4)
                                    .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
                            }
                    }
                }
                Text(shortcut.packageName)
                    .font(AppFont.mono(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }

            Spacer(minLength: 4)

            Button("Open") {
                Task { await store.openSavedApp(package: shortcut.packageName, shortcutID: shortcut.id) }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(store.isWorking)

            Button {
                editorShortcut = shortcut
            } label: {
                Image(systemName: "pencil")
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
            .help("Edit \(shortcut.name)")
            .accessibilityLabel("Edit \(shortcut.name)")

            Button {
                deletionCandidate = shortcut
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
            .foregroundStyle(AppPalette.softRed)
            .help("Remove \(shortcut.name)")
            .accessibilityLabel("Remove \(shortcut.name)")
        }
        .padding(.vertical, 5)
    }

    private var deletionPresented: Binding<Bool> {
        Binding(
            get: { deletionCandidate != nil },
            set: { if !$0 { deletionCandidate = nil } }
        )
    }

    private func save(_ shortcut: AppShortcut) {
        store.saveSavedApp(shortcut)
    }

    private func delete(_ shortcut: AppShortcut) {
        store.deleteSavedApp(id: shortcut.id)
    }
}

private struct AppShortcutEditorView: View {
    @EnvironmentObject private var store: MirandroStore
    @Environment(\.dismiss) private var dismiss

    private let shortcutID: UUID
    private let editorTitle: String
    /// Saved rows open with a read-only package; only "Tambah" may type one.
    private let packageReadOnly: Bool
    private let onSave: (AppShortcut) -> Void

    @State private var name: String
    @State private var packageName: String
    @State private var displaySpec: String
    @State private var screenOffChoice: String
    @State private var searchText = ""
    @State private var loadAttempted = false
    @State private var loadMessage: String?

    // MARK: Per-app profile state ("Profil")

    @State private var useProfile = false
    @State private var profileWidth = ""
    @State private var profileHeight = ""
    @State private var profileDPI = ""
    @State private var profileOrientation: DisplayOrientation = .auto
    /// "global", "saver", "balanced", "sharp" or "custom".
    @State private var profileQualityRaw = "global"
    @State private var profileMaxSize = ""
    @State private var profileBitrate = "8"
    @State private var profileFps = "60"
    /// "global", "h264" or "h265".
    @State private var profileCodecRaw = "global"

    init(shortcut: AppShortcut, onSave: @escaping (AppShortcut) -> Void) {
        shortcutID = shortcut.id
        editorTitle = shortcut.name.isEmpty && shortcut.packageName.isEmpty ? "Add App" : "Edit App"
        packageReadOnly = !shortcut.packageName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        switch shortcut.turnScreenOffOverride {
        case true: _screenOffChoice = State(initialValue: "off")
        case false: _screenOffChoice = State(initialValue: "on")
        case nil: _screenOffChoice = State(initialValue: "global")
        }
        _name = State(initialValue: shortcut.name)
        _packageName = State(initialValue: shortcut.packageName)
        _displaySpec = State(initialValue: shortcut.displaySpec)

        if let profile = shortcut.profile {
            _useProfile = State(initialValue: true)
            _profileWidth = State(initialValue: profile.width.map(String.init) ?? "")
            _profileHeight = State(initialValue: profile.height.map(String.init) ?? "")
            _profileDPI = State(initialValue: profile.dpi.map(String.init) ?? "")
            _profileOrientation = State(initialValue: profile.orientation)
            switch profile.qualityPreset {
            case .none:
                _profileQualityRaw = State(initialValue: "global")
            case .some(.custom):
                _profileQualityRaw = State(initialValue: "custom")
                _profileMaxSize = State(initialValue: profile.maxSize > 0 ? String(profile.maxSize) : "")
                _profileBitrate = State(initialValue: String(profile.bitrateMbps))
                _profileFps = State(initialValue: String(profile.maxFPS))
            case .some(let preset):
                _profileQualityRaw = State(initialValue: preset.rawValue)
            }
            _profileCodecRaw = State(initialValue: profile.videoCodec?.rawValue ?? "global")
        }

        self.onSave = onSave
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(editorTitle)
                .font(AppFont.ui(size: 15, weight: .semibold))

            VStack(alignment: .leading, spacing: 10) {
                labeledField("Name", text: $name, placeholder: "WhatsApp", monospaced: false)
                if packageReadOnly {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Package name")
                            .font(AppFont.ui(size: 10))
                            .foregroundStyle(.secondary)
                        Text(packageName)
                            .font(AppFont.mono(size: 11))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    labeledField("Package name", text: $packageName, placeholder: "com.whatsapp", monospaced: true)
                }
                labeledField(
                    "Virtual Display (optional)",
                    text: $displaySpec,
                    placeholder: "Default (e.g. 1920x1080/240)",
                    monospaced: true
                )

                if !packageReadOnly {
                    HStack(spacing: 6) {
                        specButton("Default", value: "")
                        specButton("1280×720/200", value: "1280x720/200")
                        specButton("1920×1080/240", value: "1920x1080/240")
                        Spacer(minLength: 0)
                    }
                }

                if !isSpecValid {
                    Text("Use format width x height / DPI, e.g., 1920x1080/240.")
                        .font(AppFont.ui(size: 10))
                        .foregroundStyle(AppPalette.amber)
                }

                HStack(spacing: 10) {
                    Text("Phone screen")
                        .font(AppFont.ui(size: 11))
                    Spacer(minLength: 8)
                    Picker("Phone screen", selection: $screenOffChoice) {
                        Text("Follow global setting").tag("global")
                        Text("Turn off").tag("off")
                        Text("Keep on").tag("on")
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                Toggle("Use custom profile", isOn: $useProfile)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .font(AppFont.ui(size: 11, weight: .semibold))

                if useProfile {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            profileNumberField("Width", text: $profileWidth, placeholder: "1920")
                            profileNumberField("Height", text: $profileHeight, placeholder: "1080")
                            profileNumberField("DPI", text: $profileDPI, placeholder: "240")
                        }
                        Text("Display size & DPI. Leave blank to use global settings.")
                            .font(AppFont.ui(size: 10))
                            .foregroundStyle(.secondary)

                        profilePickerRow("Orientation", selection: $profileOrientation) {
                            ForEach(DisplayOrientation.allCases) { orientation in
                                Text(orientation.displayName).tag(orientation)
                            }
                        }

                        profilePickerRow(
                            "Quality",
                            selection: $profileQualityRaw
                        ) {
                            Text("Follow global").tag("global")
                            Text("Saver").tag(SessionConfig.QualityPreset.saver.rawValue)
                            Text("Balanced").tag(SessionConfig.QualityPreset.balanced.rawValue)
                            Text("Sharp").tag(SessionConfig.QualityPreset.sharp.rawValue)
                            Text("Custom").tag("custom")
                        }

                        if profileQualityRaw == "custom" {
                            HStack(spacing: 8) {
                                profileNumberField("Max (px)", text: $profileMaxSize, placeholder: "Native")
                                profileNumberField("Bitrate (Mbps)", text: $profileBitrate, placeholder: "8")
                                profileNumberField("FPS", text: $profileFps, placeholder: "60")
                            }
                        }

                        profilePickerRow(
                            "Codec",
                            selection: $profileCodecRaw
                        ) {
                            Text("Follow global").tag("global")
                            Text("H.264").tag(SessionConfig.VideoCodec.h264.rawValue)
                            Text("H.265").tag(SessionConfig.VideoCodec.h265.rawValue)
                        }

                        HStack(spacing: 6) {
                            Button("Copy from global") { copyGlobalIntoProfile() }
                            Spacer(minLength: 0)
                            Button("Reset to global") { useProfile = false }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        if !profileProblems.isEmpty {
                            Text(profileProblems.joined(separator: " "))
                                .font(AppFont.ui(size: 10))
                                .foregroundStyle(AppPalette.amber)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }

            Divider()

            if !packageReadOnly {
                HStack {
                    Button {
                        Task {
                            loadAttempted = true
                            loadMessage = nil
                            await store.loadInstalledApps()
                            loadMessage = store.statusNotice
                        }
                    } label: {
                        HStack(spacing: 6) {
                            if store.isFetchingApps {
                                ProgressView().controlSize(.mini)
                            } else {
                                Image(systemName: "arrow.down.doc")
                            }
                            Text("Load from phone")
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(store.isFetchingApps)
                    Spacer(minLength: 0)
                }

                if !store.installedApps.isEmpty {
                    TextField("Search name or package", text: $searchText)
                        .textFieldStyle(.roundedBorder)
                        .font(AppFont.ui(size: 11))

                    List(filteredApps) { app in
                        Button {
                            name = app.name
                            packageName = app.packageName
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(app.name).font(AppFont.ui(size: 11))
                                Text(app.packageName)
                                    .font(AppFont.mono(size: 9))
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .listStyle(.plain)
                    .frame(minHeight: 130, maxHeight: 190)

                    if filteredApps.isEmpty {
                        Text("No apps match your search.")
                            .font(AppFont.ui(size: 10))
                            .foregroundStyle(.secondary)
                    }
                } else if loadAttempted, !store.isFetchingApps, let loadMessage {
                    Text(loadMessage)
                        .font(AppFont.ui(size: 10))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Text("Opening an app replaces the active session with a single Virtual Display to save wireless bandwidth.")
                .font(AppFont.ui(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") { save() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!canSave)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 460)
        .font(AppFont.ui(size: 12))
        .preferredColorScheme(.dark)
    }

    private var filteredApps: [InstalledApp] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = store.installedApps.filter {
            query.isEmpty
                || $0.name.localizedCaseInsensitiveContains(query)
                || $0.packageName.localizedCaseInsensitiveContains(query)
        }
        return Array(matches.prefix(100))
    }

    private var normalizedSpec: String {
        displaySpec
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "×", with: "x")
    }

    private var isSpecValid: Bool {
        if normalizedSpec.isEmpty { return true }
        let pattern = #"^[1-9]\d{1,4}x[1-9]\d{1,4}(?:/[1-9]\d{0,3})?$"#
        return normalizedSpec.range(of: pattern, options: .regularExpression) != nil
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !packageName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && isSpecValid
            && profileProblems.isEmpty
    }

    private func save() {
        guard canSave else { return }
        let screenOffOverride: Bool?
        switch screenOffChoice {
        case "off": screenOffOverride = true
        case "on": screenOffOverride = false
        default: screenOffOverride = nil
        }

        var profile: AppProfile?
        if useProfile {
            let qualityPreset: SessionConfig.QualityPreset?
            switch profileQualityRaw {
            case SessionConfig.QualityPreset.saver.rawValue: qualityPreset = .saver
            case SessionConfig.QualityPreset.balanced.rawValue: qualityPreset = .balanced
            case SessionConfig.QualityPreset.sharp.rawValue: qualityPreset = .sharp
            case "custom": qualityPreset = .custom
            default: qualityPreset = nil
            }
            profile = AppProfile(
                width: profileInt(profileWidth),
                height: profileInt(profileHeight),
                dpi: profileInt(profileDPI),
                orientation: profileOrientation,
                qualityPreset: qualityPreset,
                maxSize: profileInt(profileMaxSize) ?? 0,
                bitrateMbps: profileInt(profileBitrate) ?? 8,
                maxFPS: profileInt(profileFps) ?? 60,
                videoCodec: profileCodecRaw == "global"
                    ? nil
                    : SessionConfig.VideoCodec(rawValue: profileCodecRaw)
            )
        }

        onSave(
            AppShortcut(
                id: shortcutID,
                name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                packageName: packageName.trimmingCharacters(in: .whitespacesAndNewlines),
                displaySpec: normalizedSpec,
                turnScreenOffOverride: screenOffOverride,
                profile: profile
            )
        )
    }

    // MARK: Profile helpers

    /// Empty text means "not set" (optional field).
    private func profileInt(_ text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? nil : Int(trimmed)
    }

    /// Nil when the field is empty (optional) or holds a number in `range`.
    private func profileNumberProblem(
        _ text: String,
        label: String,
        range: ClosedRange<Int>,
        required: Bool = false
    ) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            return required ? "\(label) is required." : nil
        }
        guard let value = Int(trimmed) else {
            return "\(label) must be a number."
        }
        guard range.contains(value) else {
            return "\(label) must be \(range.lowerBound)–\(range.upperBound)."
        }
        return nil
    }

    private var profileProblems: [String] {
        guard useProfile else { return [] }
        var problems: [String] = []
        problems.append(contentsOf: [
            profileNumberProblem(profileWidth, label: "Width", range: AppProfileValidation.widthRange),
            profileNumberProblem(profileHeight, label: "Height", range: AppProfileValidation.heightRange),
            profileNumberProblem(profileDPI, label: "DPI", range: AppProfileValidation.dpiRange)
        ].compactMap { $0 })

        if profileQualityRaw == "custom" {
            if let size = profileInt(profileMaxSize), size <= 0 {
                problems.append("Max size must be a positive number.")
            }
            problems.append(contentsOf: [
                profileNumberProblem(
                    profileBitrate,
                    label: "Bitrate",
                    range: AppProfileValidation.bitrateRange,
                    required: true
                ),
                profileNumberProblem(
                    profileFps,
                    label: "FPS",
                    range: AppProfileValidation.fpsRange,
                    required: true
                )
            ].compactMap { $0 })
        }
        return problems
    }

    /// Fills the profile fields with the current global values, so the user
    /// starts from something concrete instead of a blank form.
    private func copyGlobalIntoProfile() {
        profileWidth = String(store.virtualDisplayWidth)
        profileHeight = String(store.virtualDisplayHeight)
        profileDPI = String(store.virtualDisplayDPI)
        profileOrientation = .auto
        switch store.preset {
        case .custom:
            profileQualityRaw = "custom"
            profileMaxSize = store.customMaxSize > 0 ? String(store.customMaxSize) : ""
            profileBitrate = String(max(1, store.customBitrateMbps))
            profileFps = String(max(1, store.customMaxFPS))
        case .saver, .balanced, .sharp:
            profileQualityRaw = store.preset.rawValue
        }
        profileCodecRaw = store.videoCodec.rawValue
    }

    private func profileNumberField(
        _ title: String,
        text: Binding<String>,
        placeholder: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(AppFont.ui(size: 10))
                .foregroundStyle(.secondary)
            TextField(placeholder, text: text)
                .textFieldStyle(.roundedBorder)
                .font(AppFont.mono(size: 11))
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func profilePickerRow<Selection: Hashable>(
        _ title: String,
        selection: Binding<Selection>,
        @ViewBuilder content: () -> some View
    ) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(AppFont.ui(size: 11))
            Spacer(minLength: 8)
            Picker(title, selection: selection) {
                content()
            }
            .pickerStyle(.menu)
            .labelsHidden()
        }
    }

    private func labeledField(
        _ title: String,
        text: Binding<String>,
        placeholder: String,
        monospaced: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(AppFont.ui(size: 10))
                .foregroundStyle(.secondary)
            TextField(placeholder, text: text)
                .textFieldStyle(.roundedBorder)
                .font(monospaced ? AppFont.mono(size: 11) : AppFont.ui(size: 11))
                .monospacedDigit()
        }
    }

    private func specButton(_ title: String, value: String) -> some View {
        Button(title) { displaySpec = value }
            .buttonStyle(.bordered)
            .buttonBorderShape(.roundedRectangle(radius: 6))
            .controlSize(.mini)
            .monospacedDigit()
    }
}

// MARK: - Installed apps manager

/// "Aplikasi terpasang" sheet: third-party apps only, with a search field
/// and a per-row action menu (Buka / Hentikan paksa / Hapus data / Copot
/// pemasangan). Destructive actions confirm first; protected packages
/// (Tailscale — the remote link to the phone) never get them, and the
/// engine refuses them again even if something slips past the UI.
private struct InstalledAppsManagerSheet: View {
    @EnvironmentObject private var store: MirandroStore
    @Environment(\.dismiss) private var dismiss

    @State private var searchText = ""
    @State private var loadAttempted = false
    @State private var loadMessage: String?
    @State private var pendingClearApp: InstalledApp?
    @State private var pendingUninstallApp: InstalledApp?

    private var filteredApps: [InstalledApp] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = store.installedApps.filter {
            query.isEmpty
                || $0.name.localizedCaseInsensitiveContains(query)
                || $0.packageName.localizedCaseInsensitiveContains(query)
        }
        return Array(matches.prefix(150))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Installed apps")
                .font(AppFont.ui(size: 15, weight: .semibold))

            Text("Third-party apps only. Actions run via adb on the active device.")
                .font(AppFont.ui(size: 10.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Button {
                    Task { await reload() }
                } label: {
                    HStack(spacing: 6) {
                        if store.isFetchingApps {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "arrow.down.doc")
                        }
                        Text("Reload")
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(store.isFetchingApps)

                TextField("Search name or package", text: $searchText)
                    .textFieldStyle(.roundedBorder)
                    .font(AppFont.ui(size: 11))
            }

            if store.isFetchingApps, store.installedApps.isEmpty {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Loading app list…")
                        .font(AppFont.ui(size: 11))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 12)
            } else if !filteredApps.isEmpty {
                List(filteredApps) { app in
                    managerRow(app)
                }
                .listStyle(.plain)
                .frame(minHeight: 220, maxHeight: 380)
            } else if let loadMessage {
                Text(loadMessage)
                    .font(AppFont.ui(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 12)
            } else if loadAttempted {
                Text("No apps match your search.")
                    .font(AppFont.ui(size: 11))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 12)
            }

            Label(
                "Lock icon = protected by Mirandro (required for remote Tailscale access).",
                systemImage: "lock.fill"
            )
            .font(AppFont.ui(size: 10))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            HStack {
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(18)
        .frame(width: 460)
        .font(AppFont.ui(size: 12))
        .preferredColorScheme(.dark)
        .task {
            if store.installedApps.isEmpty, !store.isFetchingApps {
                await reload()
            }
        }
        .confirmationDialog(
            pendingClearApp.map { "Clear data for \($0.name)?" } ?? "",
            isPresented: clearDialogPresented,
            titleVisibility: .visible
        ) {
            Button("Clear data", role: .destructive) {
                if let app = pendingClearApp {
                    Task { await store.clearInstalledAppData(app) }
                }
                pendingClearApp = nil
            }
            Button("Cancel", role: .cancel) { pendingClearApp = nil }
        } message: {
            if let app = pendingClearApp {
                Text("All data for this app on the phone will be erased.\nPackage: \(app.packageName)")
            }
        }
        .confirmationDialog(
            pendingUninstallApp.map { "Uninstall \($0.name)?" } ?? "",
            isPresented: uninstallDialogPresented,
            titleVisibility: .visible
        ) {
            Button("Uninstall", role: .destructive) {
                if let app = pendingUninstallApp {
                    Task { await store.uninstallInstalledApp(app) }
                }
                pendingUninstallApp = nil
            }
            Button("Cancel", role: .cancel) { pendingUninstallApp = nil }
        } message: {
            if let app = pendingUninstallApp {
                Text("This app will be uninstalled from the phone.\nPackage: \(app.packageName)")
            }
        }
    }

    // MARK: Row

    private func managerRow(_ app: InstalledApp) -> some View {
        let isProtected = store.isProtectedAppPackage(app.packageName)

        return HStack(alignment: .center, spacing: 8) {
            if isProtected {
                Image(systemName: "lock.fill")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(AppPalette.amber)
                    .help("Protected: required for Tailscale connection.")
                    .accessibilityLabel("\(app.name) is protected")
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(app.name)
                    .font(AppFont.ui(size: 11.5, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(app.packageName)
                    .font(AppFont.mono(size: 9.5))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 4)

            Menu {
                Button("Open") {
                    Task { await store.openInstalledApp(package: app.packageName, name: app.name) }
                }
                .disabled(store.isWorking)

                Divider()

                Button("Force stop") {
                    Task { await store.forceStopInstalledApp(app) }
                }
                .disabled(isProtected || store.isPerformingAppAction)

                Button("Clear data…", role: .destructive) {
                    pendingClearApp = app
                }
                .disabled(isProtected || store.isPerformingAppAction)

                Button("Uninstall…", role: .destructive) {
                    pendingUninstallApp = app
                }
                .disabled(isProtected || store.isPerformingAppAction)

                if isProtected {
                    Divider()
                    Button("Protected: required for Tailscale connection.") {}
                        .disabled(true)
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 18, height: 14)
                    .contentShape(Rectangle())
            }
            .menuIndicator(.hidden)
            .fixedSize()
            .disabled(store.isPerformingAppAction)
            .accessibilityLabel("Actions for \(app.name)")
            .help("Open, force stop, clear data, or uninstall \(app.name)")
        }
        .padding(.vertical, 3)
    }

    // MARK: Helpers

    private func reload() async {
        loadAttempted = true
        loadMessage = nil
        await store.loadInstalledApps()
        loadMessage = store.statusNotice
    }

    private var clearDialogPresented: Binding<Bool> {
        Binding(
            get: { pendingClearApp != nil },
            set: { if !$0 { pendingClearApp = nil } }
        )
    }

    private var uninstallDialogPresented: Binding<Bool> {
        Binding(
            get: { pendingUninstallApp != nil },
            set: { if !$0 { pendingUninstallApp = nil } }
        )
    }
}
