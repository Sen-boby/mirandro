import SwiftUI

/// "File" tab: a read-only browser of the phone's storage over the active
/// connection, plus "Tarik ke Mac" (adb pull into ~/Downloads/Mirandro).
/// Nothing on the phone is ever deleted, renamed, pushed or edited here.
struct PhoneFilesTabView: View {
    @EnvironmentObject private var store: MirandroStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var filterText = ""

    private var serial: String? { store.activePhoneSerial }

    private var filteredEntries: [PhoneFileEntry] {
        let query = filterText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return store.phoneFileEntries }
        return store.phoneFileEntries.filter {
            $0.name.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if serial != nil {
                browser
            } else {
                emptyState
            }
        }
    }

    // MARK: Empty state

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "iphone")
                .font(.system(size: 22))
                .foregroundStyle(AppPalette.secondaryLabel)
                .accessibilityHidden(true)
            Text("Connect a phone to browse files.")
                .font(AppFont.ui(size: 12))
                .foregroundStyle(AppPalette.secondaryLabel)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
        .accessibilityElement(children: .combine)
    }

    // MARK: Browser

    private var browser: some View {
        VStack(alignment: .leading, spacing: 10) {
            toolbar
            filterAndShortcutRow
            Divider()
            listing
            pullSection
        }
        .onAppear {
            store.ensurePhoneFilesLoaded()
        }
        .onChange(of: serial) { _, newSerial in
            // Reconnected or switched transport: what's on screen may be
            // stale, so reload the current folder (or start fresh).
            guard newSerial != nil else { return }
            let path = store.phoneFilePath.isEmpty ? "/sdcard" : store.phoneFilePath
            Task { await store.loadPhoneFiles(path: path) }
        }
        .onChange(of: store.phoneFilePath) { _, _ in
            filterText = ""
        }
    }

    private var toolbar: some View {
        HStack(alignment: .center, spacing: 8) {
            Button {
                store.goBackInPhoneFiles()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 14, height: 14)
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
            .disabled(!store.canGoBackInPhoneFiles || store.isListingPhoneFiles)
            .help("Up one folder")
            .accessibilityLabel("Up one folder")

            breadcrumb

            Spacer(minLength: 4)

            Button {
                let path = store.phoneFilePath.isEmpty ? "/sdcard" : store.phoneFilePath
                Task { await store.loadPhoneFiles(path: path) }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 14, height: 14)
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
            .disabled(store.isListingPhoneFiles || store.isPullingPhoneFiles)
            .help("Reload this folder")
            .accessibilityLabel("Reload this folder")
        }
    }

    private var breadcrumb: some View {
        HStack(alignment: .center, spacing: 4) {
            let crumbs = store.phoneFileBreadcrumb
            ForEach(Array(crumbs.enumerated()), id: \.offset) { index, crumb in
                HStack(alignment: .center, spacing: 4) {
                    if index > 0 {
                        Text("›")
                            .font(AppFont.ui(size: 10))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                    Button(crumb.label) {
                        store.navigateToPhoneDirectory(crumb.path)
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                    .font(
                        AppFont.ui(
                            size: 10.5,
                            weight: index == crumbs.count - 1 ? .semibold : .regular
                        )
                    )
                    .foregroundStyle(
                        index == crumbs.count - 1 ? .primary : AppPalette.secondaryLabel
                    )
                    .disabled(store.isListingPhoneFiles)
                    .lineLimit(1)
                }
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Location: \(store.phoneFilePath.isEmpty ? "/sdcard" : store.phoneFilePath)")
    }

    private var filterAndShortcutRow: some View {
        HStack(alignment: .center, spacing: 8) {
            HStack(alignment: .center, spacing: 5) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
                TextField("Filter name", text: $filterText)
                    .textFieldStyle(.roundedBorder)
                    .font(AppFont.ui(size: 11))
                    .controlSize(.small)
            }

            Spacer(minLength: 0)

            Button {
                store.pullRecentPhoneCaptures()
            } label: {
                HStack(alignment: .center, spacing: 5) {
                    if store.isFindingRecentCaptures {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: "photo.on.rectangle")
                            .font(.system(size: 10, weight: .medium))
                    }
                    Text("Recent photos & screenshots")
                        .lineLimit(1)
                }
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.roundedRectangle(radius: 6))
            .controlSize(.small)
            .disabled(store.isPullingPhoneFiles || store.isFindingRecentCaptures)
            .help("Pull the 5 newest photos/screenshots from DCIM/Camera and Pictures/Screenshots")
        }
    }

    // MARK: Listing

    @ViewBuilder
    private var listing: some View {
        if store.isListingPhoneFiles {
            HStack(alignment: .center, spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Loading…")
                    .font(AppFont.ui(size: 11))
                    .foregroundStyle(AppPalette.secondaryLabel)
            }
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        } else if let notice = store.phoneFileNotice {
            Text(notice)
                .font(AppFont.ui(size: 11.5, weight: .medium))
                .foregroundStyle(AppPalette.amber)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 12)
        } else if filteredEntries.isEmpty {
            Text(store.phoneFileEntries.isEmpty ? "This folder is empty." : "No items match the filter.")
                .font(AppFont.ui(size: 11.5))
                .foregroundStyle(AppPalette.secondaryLabel)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 12)
        } else {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(filteredEntries.enumerated()), id: \.element.id) { index, entry in
                    if index > 0 { Divider() }
                    PhoneFileRow(
                        entry: entry,
                        isSelected: store.selectedPhoneFileNames.contains(entry.name),
                        disabled: store.isPullingPhoneFiles,
                        onToggle: { store.togglePhoneFileSelection(entry) },
                        onOpen: {
                            if entry.isDirectory || entry.isSymlink {
                                store.navigateIntoPhoneDirectory(entry)
                            } else {
                                store.togglePhoneFileSelection(entry)
                            }
                        }
                    )
                }
            }
        }
    }

    // MARK: Pull section

    @ViewBuilder
    private var pullSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()

            if store.isPullingPhoneFiles {
                HStack(alignment: .center, spacing: 8) {
                    Group {
                        if let percent = store.phonePullPercent {
                            ProgressView(value: Double(percent))
                                .progressViewStyle(.linear)
                        } else {
                            ProgressView()
                        }
                    }
                    .controlSize(.small)
                    .frame(maxWidth: 160)

                    Text(
                        "Pulling \(store.phonePullIndex + 1)/\(store.phonePullTotal) · \(store.phonePullCurrentName)"
                    )
                    .font(AppFont.ui(size: 10.5, weight: .medium))
                    .monospacedDigit()
                    .lineLimit(1)
                    .truncationMode(.middle)

                    Spacer(minLength: 4)

                    Button("Cancel") {
                        store.cancelPhonePull()
                    }
                    .buttonStyle(.bordered)
                    .tint(AppPalette.softRed)
                    .controlSize(.small)
                    .help("Stop the current pull")
                }
            } else if let summary = store.phonePullSummary {
                HStack(alignment: .center, spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(AppPalette.emerald)
                        .accessibilityHidden(true)
                    Text(summary)
                        .font(AppFont.ui(size: 11, weight: .medium))
                        .monospacedDigit()
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    if store.phonePullDestination != nil {
                        Button("Show in Finder") {
                            store.openPhonePullsFolder()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help("Open ~/Downloads/Mirandro in Finder")
                    }
                }
            }

            HStack(alignment: .center, spacing: 8) {
                Button {
                    store.pullSelectedPhoneFiles()
                } label: {
                    Label(store.phonePullButtonTitle, systemImage: "arrow.down.circle")
                        .lineLimit(1)
                }
                .buttonStyle(.borderedProminent)
                .tint(AppPalette.emerald)
                .buttonBorderShape(.roundedRectangle(radius: 7))
                .controlSize(.small)
                .disabled(
                    store.selectedPhoneFileNames.isEmpty
                        || store.isPullingPhoneFiles
                        || store.isListingPhoneFiles
                )
                .help("Copy selected items to ~/Downloads/Mirandro")

                if !store.selectedPhoneFileNames.isEmpty, !store.isPullingPhoneFiles {
                    Button("Clear selection") {
                        store.clearPhoneFileSelection()
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                    .foregroundStyle(AppPalette.secondaryLabel)
                }

                Spacer(minLength: 0)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: store.isPullingPhoneFiles)
    }
}

// MARK: - Row

private struct PhoneFileRow: View {
    let entry: PhoneFileEntry
    let isSelected: Bool
    let disabled: Bool
    let onToggle: () -> Void
    let onOpen: () -> Void

    private var iconName: String {
        if entry.isSymlink { return "link" }
        return entry.isDirectory ? "folder.fill" : "doc"
    }

    /// Folders (and symlinks, whose target is unknown) open on tap; file
    /// rows toggle their selection on tap.
    private var opensOnTap: Bool { entry.isDirectory || entry.isSymlink }

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Button(action: onToggle) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(isSelected ? AppPalette.emerald : Color(nsColor: .tertiaryLabelColor))
                    .frame(width: 14, height: 14)
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
            .disabled(disabled)
            .help(isSelected ? "Deselect \(entry.name)" : "Select \(entry.name)")
            .accessibilityLabel(isSelected ? "Deselect \(entry.name)" : "Select \(entry.name)")

            Button(action: onOpen) {
                HStack(alignment: .center, spacing: 8) {
                    Image(systemName: iconName)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(AppPalette.secondaryLabel)
                        .frame(width: 14)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.name)
                            .font(AppFont.ui(size: 11.5, weight: .medium))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        HStack(alignment: .center, spacing: 6) {
                            if !entry.isDirectory && !entry.isSymlink {
                                Text(PhoneFileRowFormatter.size(entry.sizeBytes))
                            }
                            if let date = entry.modifiedAt {
                                Text(PhoneFileRowFormatter.date(date))
                            }
                        }
                        .font(AppFont.mono(size: 9.5))
                        .monospacedDigit()
                        .foregroundStyle(AppPalette.secondaryLabel)
                        .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    if opensOnTap {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(disabled)
            .accessibilityLabel(
                "\(entry.name)\(entry.isDirectory ? ", folder" : entry.isSymlink ? ", link" : "")"
            )
        }
        .padding(.vertical, 5)
    }
}

// MARK: - Row formatting

@MainActor
private enum PhoneFileRowFormatter {
    private static let byteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "d MMM HH:mm"
        return formatter
    }()

    static func size(_ bytes: Int64) -> String {
        byteFormatter.string(fromByteCount: bytes)
    }

    static func date(_ date: Date) -> String {
        dateFormatter.string(from: date)
    }
}
