import Charts
import SwiftUI

private enum BatteryHistoryWindow: String, CaseIterable, Identifiable {
    case sixHours = "6h"
    case oneDay = "24h"
    case week = "7d"

    var id: String { rawValue }

    var seconds: TimeInterval {
        switch self {
        case .sixHours: return 6 * 3600
        case .oneDay: return 24 * 3600
        case .week: return 7 * 24 * 3600
        }
    }
}

/// Popover behind the battery/temperature readout in the header: one line
/// chart for the level and one for the temperature over 6 h / 24 h / 7 days.
/// Unreachable periods appear as gaps — the samples are split into segments
/// and each segment is its own series, so nothing is interpolated across a
/// missing phone.
struct BatteryHistoryPopoverView: View {
    @EnvironmentObject private var store: MirandroStore
    @State private var window: BatteryHistoryWindow = .sixHours

    private var windowStart: Date {
        Date().addingTimeInterval(-window.seconds)
    }

    private var windowSamples: [BatterySample] {
        store.batteryHistory.samples(since: windowStart)
    }

    private var segments: [[BatterySample]] {
        store.batteryHistory.segments(since: windowStart)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("History range", selection: $window) {
                ForEach(BatteryHistoryWindow.allCases) { range in
                    Text(range.rawValue).tag(range)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)

            if windowSamples.count < 2 {
                emptyState
            } else {
                currentReadout
                levelChart
                temperatureChart
            }

            footer
        }
        .padding(14)
        .frame(width: 340)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(accessibilitySummary)
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("No history yet")
                .font(AppFont.ui(size: 12.5, weight: .semibold))
            Text("One sample per minute while the phone is reachable, kept for up to 7 days.")
                .font(AppFont.ui(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 10)
    }

    private var currentReadout: some View {
        HStack(spacing: 8) {
            if let latest = windowSamples.last {
                Text("\(latest.level)% · \(latest.temperature, format: .number.precision(.fractionLength(1)))°C")
                    .font(AppFont.mono(size: 12, weight: .semibold))
                    .monospacedDigit()
            }
            Spacer(minLength: 0)
            Text("\(windowSamples.count) samples")
                .font(AppFont.mono(size: 10))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }

    private var levelChart: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Battery (%)")
                .font(AppFont.ui(size: 10))
                .foregroundStyle(.secondary)
            Chart {
                ForEach(Array(segments.enumerated()), id: \.offset) { index, segment in
                    ForEach(segment, id: \.time) { sample in
                        levelLine(sample, segment: index)
                    }
                }
                RuleMark(y: .value("Limit", store.chargeReminderThreshold))
                    .foregroundStyle(AppPalette.amber.opacity(0.55))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            .chartForegroundStyleScale(range: [AppPalette.emerald])
            .chartYScale(domain: 0...100)
            .chartXAxis { xAxis }
            .chartYAxis { yAxis([0, 50, 100], unit: "%") }
            .frame(height: 104)
        }
    }

    private func levelLine(_ sample: BatterySample, segment index: Int) -> some ChartContent {
        LineMark(
            x: .value("Time", sample.date),
            y: .value("Level", sample.level)
        )
        .foregroundStyle(by: .value("Segment", index))
    }

    private var temperatureChart: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Temperature (°C)")
                .font(AppFont.ui(size: 10))
                .foregroundStyle(.secondary)
            Chart {
                ForEach(Array(segments.enumerated()), id: \.offset) { index, segment in
                    ForEach(segment, id: \.time) { sample in
                        temperatureLine(sample, segment: index)
                    }
                }
            }
            .chartForegroundStyleScale(range: [AppPalette.amber])
            .chartYScale(domain: temperatureDomain)
            .chartXAxis { xAxis }
            .chartYAxis { yAxis(temperatureTicks, unit: "°") }
            .frame(height: 104)
        }
    }

    private func temperatureLine(_ sample: BatterySample, segment index: Int) -> some ChartContent {
        LineMark(
            x: .value("Time", sample.date),
            y: .value("Temperature", sample.temperature)
        )
        .foregroundStyle(by: .value("Segment", index))
    }

    private var temperatureDomain: ClosedRange<Double> {
        let values = windowSamples.map(\.temperature)
        let low = (values.min() ?? 25) - 1
        let high = (values.max() ?? 40) + 1
        let span = max(high - low, 5)
        let mid = (high + low) / 2
        return (mid - span / 2)...(mid + span / 2)
    }

    private var temperatureTicks: [Double] {
        let domain = temperatureDomain
        let low = (domain.lowerBound / 5).rounded(.up) * 5
        var ticks: [Double] = []
        var value = low
        while value <= domain.upperBound {
            ticks.append(value)
            value += 5
        }
        return ticks
    }

    private var xAxis: some AxisContent {
        AxisMarks(values: .automatic(desiredCount: 4)) { value in
            AxisGridLine()
                .foregroundStyle(Color(nsColor: .separatorColor).opacity(0.5))
            AxisValueLabel {
                if let date = value.as(Date.self) {
                    Text(date, format: window == .week
                        ? Date.FormatStyle().day().month(.abbreviated)
                        : Date.FormatStyle().hour().minute())
                        .font(AppFont.mono(size: 9))
                        .monospacedDigit()
                        .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                }
            }
        }
    }

    private func yAxis(_ ticks: [Double], unit: String) -> some AxisContent {
        AxisMarks(values: ticks) { value in
            AxisValueLabel {
                if let number = value.as(Double.self) {
                    Text("\(Int(number))\(unit)")
                        .font(AppFont.mono(size: 9))
                        .monospacedDigit()
                        .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Text(segments.count > 1
                ? "Disconnects appear as gaps."
                : "One sample per minute while the phone is reachable.")
                .font(AppFont.ui(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button("Clear history", role: .destructive) {
                store.batteryHistory.clear()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(AppPalette.softRed)
            .disabled(windowSamples.isEmpty)
        }
    }

    private var accessibilitySummary: String {
        let samples = windowSamples
        guard samples.count >= 2 else {
            return "Battery history chart: not enough data yet."
        }
        let levels = samples.map(\.level)
        let temperatures = samples.map(\.temperature)
        return """
        \(window.rawValue) history line chart: battery between \
        \(levels.min() ?? 0) and \(levels.max() ?? 0) percent, temperature between \
        \(String(format: "%.1f", temperatures.min() ?? 0)) and \
        \(String(format: "%.1f", temperatures.max() ?? 0)) degrees Celsius, \
        \(segments.count) recorded segment\(segments.count == 1 ? "" : "s").
        """
    }
}
