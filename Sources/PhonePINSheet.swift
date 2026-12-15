import SwiftUI

struct PhonePINSheet: View {
    @EnvironmentObject private var store: MirandroStore
    @State private var pin = ""
    @State private var isSaving = false
    @FocusState private var isPINFieldFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Save Phone PIN")
                .font(AppFont.ui(size: 16, weight: .semibold))

            VStack(alignment: .leading, spacing: 7) {
                Text("Phone PIN")
                    .font(AppFont.ui(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                SecureField("4–16 digits", text: pinBinding)
                    .textFieldStyle(.roundedBorder)
                    .font(AppFont.mono(size: 14))
                    .focused($isPINFieldFocused)
                    .disabled(isSaving)
                    .onSubmit(saveIfValid)
                Text("Digits only, 4–16 digits.")
                    .font(AppFont.ui(size: 10))
                    .foregroundStyle(.secondary)
            }

            Text("The PIN is stored in macOS Keychain. Mirandro prompts for Touch ID or your Mac password every time it is used.")
                .font(AppFont.ui(size: 10.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Button("Cancel") {
                    store.isShowingPhonePINSheet = false
                }
                .buttonStyle(.bordered)
                .disabled(isSaving)

                Spacer()

                Button {
                    saveIfValid()
                } label: {
                    HStack(spacing: 6) {
                        if isSaving { ProgressView().controlSize(.mini) }
                        Text("Save to Keychain")
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(AppPalette.emerald)
                .disabled(!isValidPhonePIN(pin) || isSaving)
            }
        }
        .padding(20)
        .frame(width: 360)
        .onAppear {
            pin = ""
            isPINFieldFocused = true
        }
        .onDisappear {
            pin = ""
        }
        .interactiveDismissDisabled(isSaving)
        .alert(store.errorTitle, isPresented: $store.isShowingError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.errorMessage)
        }
    }

    private var pinBinding: Binding<String> {
        Binding(
            get: { pin },
            set: { newValue in
                pin = String(newValue.filter { $0.isASCII && $0.isNumber }.prefix(16))
            }
        )
    }

    private func saveIfValid() {
        guard isValidPhonePIN(pin), !isSaving else { return }
        isSaving = true
        Task {
            let saved = await store.savePhonePIN(pin)
            if !saved { isSaving = false }
        }
    }
}
