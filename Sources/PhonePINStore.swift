import Foundation
import LocalAuthentication
import Security

func isValidPhonePIN(_ pin: String) -> Bool {
    (4...16).contains(pin.count) && pin.allSatisfy { $0.isASCII && $0.isNumber }
}

enum PhonePINStoreError: LocalizedError, Sendable {
    case authenticationCancelled
    case authenticationFailed(String)
    case keychain(OSStatus, String)
    case invalidStoredPIN

    var errorDescription: String? {
        switch self {
        case .authenticationCancelled:
            return "Authentication cancelled. PIN was not read."
        case .authenticationFailed(let detail):
            return "Mac authentication failed: \(detail)"
        case .keychain(_, let detail):
            return "Keychain error: \(detail)"
        case .invalidStoredPIN:
            return "Stored PIN in Keychain is invalid. Delete it and save a 4–16 digit PIN."
        }
    }
}

enum PhonePINReadResult: Sendable {
    case success(String)
    case missing
    case failure(PhonePINStoreError)
}

enum PhonePINStore {
    private static let service = "com.mirandro.app.unlock"
    private static let account = "phone"

    private static var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    /// Metadata only: this never returns the secret and never stands in for
    /// the LocalAuthentication gate used by `readAfterAuthentication`.
    static func containsPIN() async -> Result<Bool, PhonePINStoreError> {
        var query = baseQuery
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        query[kSecReturnAttributes as String] = true
        query[kSecReturnData as String] = false

        let status = SecItemCopyMatching(query as CFDictionary, nil)
        switch status {
        case errSecSuccess:
            return .success(true)
        case errSecItemNotFound:
            return .success(false)
        default:
            return .failure(keychainError(status))
        }
    }

    static func save(_ pin: String) async -> Result<Void, PhonePINStoreError> {
        guard isValidPhonePIN(pin) else {
            return .failure(.invalidStoredPIN)
        }

        let data = Data(pin.utf8)
        var query = baseQuery
        let updateStatus = SecItemUpdate(
            query as CFDictionary,
            [kSecValueData as String: data] as CFDictionary
        )
        if updateStatus == errSecSuccess {
            return .success(())
        }
        guard updateStatus == errSecItemNotFound else {
            return .failure(keychainError(updateStatus))
        }

        query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
        query[kSecValueData as String] = data
        let addStatus = SecItemAdd(query as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            return .failure(keychainError(addStatus))
        }
        return .success(())
    }

    static func delete() async -> Result<Void, PhonePINStoreError> {
        let status = SecItemDelete(baseQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            return .failure(keychainError(status))
        }
        return .success(())
    }

    /// The only function that requests kSecReturnData. Authentication uses the
    /// broader device-owner policy so either Touch ID or the Mac password works.
    static func readAfterAuthentication() async -> PhonePINReadResult {
        let context = LAContext()
        let reason = "Mirandro requires Touch ID or your Mac password to read the phone PIN."
        var availabilityError: NSError?
        guard context.canEvaluatePolicy(
            .deviceOwnerAuthentication,
            error: &availabilityError
        ) else {
            let detail = availabilityError?.localizedDescription
                ?? "Touch ID or Mac password is not available."
            return .failure(.authenticationFailed(detail))
        }

        do {
            try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        } catch let error as LAError {
            switch error.code {
            case .userCancel, .appCancel, .systemCancel:
                return .failure(.authenticationCancelled)
            default:
                return .failure(.authenticationFailed(error.localizedDescription))
            }
        } catch {
            return .failure(.authenticationFailed(error.localizedDescription))
        }

        var query = baseQuery
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        query[kSecReturnData as String] = true
        query[kSecReturnAttributes as String] = false

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        switch status {
        case errSecSuccess:
            guard let data = item as? Data,
                  let pin = String(data: data, encoding: .utf8),
                  isValidPhonePIN(pin) else {
                return .failure(.invalidStoredPIN)
            }
            return .success(pin)
        case errSecItemNotFound:
            return .missing
        case errSecUserCanceled:
            return .failure(.authenticationCancelled)
        default:
            return .failure(keychainError(status))
        }
    }

    private static func keychainError(_ status: OSStatus) -> PhonePINStoreError {
        let detail = SecCopyErrorMessageString(status, nil) as String? ?? "code \(status)"
        return .keychain(status, detail)
    }
}
