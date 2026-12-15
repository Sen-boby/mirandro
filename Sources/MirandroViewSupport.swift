import SwiftUI

enum AppPalette {
    static var emerald: Color { Color(red: 0.20, green: 0.62, blue: 0.46) }
    static var softRed: Color { Color(red: 0.80, green: 0.32, blue: 0.34) }
    static var amber: Color { Color(red: 0.91, green: 0.68, blue: 0.25) }
    static var secondaryLabel: Color { Color(nsColor: .secondaryLabelColor) }
}

@MainActor
extension MirandroStore {
    func binding<Value>(_ keyPath: ReferenceWritableKeyPath<MirandroStore, Value>) -> Binding<Value> {
        Binding(
            get: { self[keyPath: keyPath] },
            set: { self[keyPath: keyPath] = $0 }
        )
    }
}

struct MirandroSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(AppFont.ui(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct MirandroToggleRow: View {
    let title: String
    @Binding var isOn: Bool
    var note: String?
    var disabled = false

    init(
        _ title: String,
        isOn: Binding<Bool>,
        note: String? = nil,
        disabled: Bool = false
    ) {
        self.title = title
        _isOn = isOn
        self.note = note
        self.disabled = disabled
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(AppFont.ui(size: 12.5))
                if let note {
                    Text(note)
                        .font(AppFont.ui(size: 10))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(AppPalette.emerald)
        }
        .opacity(disabled ? 0.45 : 1)
        .disabled(disabled)
    }
}

struct MirandroFolderRow: View {
    let title: String
    let path: String
    let action: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(AppFont.ui(size: 12))
                Text(path)
                    .font(AppFont.mono(size: 10))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
            Spacer(minLength: 8)
            Button(action: action) {
                Label("Open in Finder", systemImage: "folder")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }
}

struct MirandroCompactNumberField: View {
    @Binding var value: Int
    var width: CGFloat = 56
    var accessibilityTitle: String

    var body: some View {
        TextField(accessibilityTitle, value: $value, format: .number.grouping(.never))
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.trailing)
            .font(AppFont.mono(size: 12))
            .monospacedDigit()
            .frame(width: width)
    }
}

struct MirandroLabeledNumberField: View {
    let title: String
    @Binding var value: Int
    let unit: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(AppFont.ui(size: 10))
                .foregroundStyle(.secondary)
            HStack(spacing: 4) {
                MirandroCompactNumberField(
                    value: $value,
                    width: 58,
                    accessibilityTitle: title
                )
                Text(unit)
                    .font(AppFont.ui(size: 10))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct MirandroSparkline: View {
    let values: [Double]
    let color: Color

    var body: some View {
        Canvas { context, size in
            var baseline = Path()
            baseline.move(to: CGPoint(x: 0, y: size.height - 0.5))
            baseline.addLine(to: CGPoint(x: size.width, y: size.height - 0.5))
            context.stroke(
                baseline,
                with: .color(Color(nsColor: .separatorColor).opacity(0.6)),
                lineWidth: 0.5
            )

            guard values.count > 1 else { return }
            let maximum = max(60, values.max() ?? 60)
            let step = size.width / CGFloat(max(values.count - 1, 1))
            var line = Path()

            for (index, value) in values.enumerated() {
                let x = CGFloat(index) * step
                let ratio = min(max(value / maximum, 0), 1)
                let point = CGPoint(x: x, y: size.height - CGFloat(ratio) * size.height)
                if index == 0 {
                    line.move(to: point)
                } else {
                    line.addLine(to: point)
                }
            }

            context.stroke(
                line,
                with: .color(color.opacity(0.9)),
                style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round)
            )
        }
        .accessibilityHidden(true)
    }
}
