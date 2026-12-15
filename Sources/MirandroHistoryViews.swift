import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// "Lihat riwayat…" sheet: the last 30 sessions with the six requested
/// columns. Uses the same calm sheet chrome as the other Mirandro sheets.
struct HistorySessionsSheet: View {
    @EnvironmentObject private var store: MirandroStore
    @Environment(\.dismiss) private var dismiss

    private var sessions: [HistorySession] {
        Array(store.historySessions().suffix(30).reversed())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Session History")
                .font(AppFont.ui(size: 15, weight: .semibold))

            Text("Last 30 sessions. Estimated data uses bitrate × duration ÷ 8.")
                .font(AppFont.ui(size: 10.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if sessions.isEmpty {
                Text("No sessions recorded yet.")
                    .font(AppFont.ui(size: 11))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 18)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ScrollView {
                    Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                        GridRow {
                            header("Date")
                            header("Mode")
                            header("Duration")
                            header("Avg Ping")
                            header("Drops")
                            header("Est. Data")
                        }
                        Divider().gridCellUnsizedAxes(.horizontal)
                        ForEach(sessions) { session in
                            GridRow {
                                Text(MirandroHistoryAnalytics.dateTime(session.startedAt))
                                    .font(AppFont.ui(size: 10.5))
                                    .lineLimit(1)
                                Text(session.mode)
                                    .font(AppFont.ui(size: 10.5))
                                    .lineLimit(1)
                                Text(shortDuration(session.durationSec))
                                    .font(AppFont.mono(size: 10))
                                    .monospacedDigit()
                                Text(MirandroHistoryAnalytics.formatPing(session.avgPingMs))
                                    .font(AppFont.mono(size: 10))
                                    .monospacedDigit()
                                Text("\(session.drops)")
                                    .font(AppFont.mono(size: 10))
                                    .monospacedDigit()
                                Text(MirandroHistoryAnalytics.formatEstimated(session.estimatedMB))
                                    .font(AppFont.mono(size: 10))
                                    .monospacedDigit()
                                    .lineLimit(1)
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(minHeight: 180, maxHeight: 360)
            }

            HStack {
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(18)
        .frame(width: 650)
        .font(AppFont.ui(size: 12))
        .preferredColorScheme(.dark)
    }

    private func header(_ title: String) -> some View {
        Text(title)
            .font(AppFont.ui(size: 10, weight: .semibold))
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }

    private func shortDuration(_ seconds: Double?) -> String {
        guard let seconds, seconds.isFinite else { return "—" }
        let total = max(0, Int(seconds.rounded()))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 { return "\(hours)h \(String(format: "%02d", minutes))m" }
        if minutes > 0 { return "\(minutes)m \(String(format: "%02d", secs))s" }
        return "\(secs)s"
    }
}

/// "Ekspor ke Markdown…" range sheet. After choosing a range it opens an
/// NSSavePanel named `riwayat-mirandro-YYYY-MM-DD.md`.
struct HistoryExportSheet: View {
    @EnvironmentObject private var store: MirandroStore
    @Environment(\.dismiss) private var dismiss
    @State private var range: HistoryExportRange = .sevenDays

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Export to Markdown")
                .font(AppFont.ui(size: 15, weight: .semibold))

            Text("Choose the history range to export.")
                .font(AppFont.ui(size: 10.5))
                .foregroundStyle(.secondary)

            Picker("Range", selection: $range) {
                ForEach(HistoryExportRange.allCases) { option in
                    Text(option.title).tag(option)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            HStack {
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Export…") {
                    let selected = range
                    dismiss()
                    DispatchQueue.main.async {
                        presentSavePanel(range: selected)
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(AppPalette.emerald)
            }
        }
        .padding(18)
        .frame(width: 340)
        .font(AppFont.ui(size: 12))
        .preferredColorScheme(.dark)
    }

    private func presentSavePanel(range: HistoryExportRange) {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyy-MM-dd"

        let panel = NSSavePanel()
        panel.title = "Export Mirandro History"
        panel.nameFieldStringValue = "mirandro-history-\(formatter.string(from: Date())).md"
        panel.canCreateDirectories = true
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        if let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first {
            panel.directoryURL = downloads
        }
        if panel.runModal() == .OK, let url = panel.url {
            store.exportHistoryMarkdown(range: range, to: url)
        }
    }
}
