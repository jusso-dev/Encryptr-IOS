import Foundation
import LocalAuthentication

/// Face ID / Touch ID gate. A fresh LAContext per attempt — contexts are
/// single-use after evaluation.
struct BiometricLockService: Sendable {
    enum BiometryKind: Sendable {
        case faceID
        case touchID
        case none
    }

    var availableBiometry: BiometryKind {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else {
            return .none
        }
        switch context.biometryType {
        case .faceID: return .faceID
        case .touchID: return .touchID
        default: return .none
        }
    }

    /// Falls back to device passcode so users are never locked out of their
    /// own data by a failed biometric read.
    func authenticate(reason: String) async -> Bool {
        let context = LAContext()
        context.localizedCancelTitle = String(localized: "Cancel")
        do {
            return try await context.evaluatePolicy(
                .deviceOwnerAuthentication,
                localizedReason: reason
            )
        } catch {
            return false
        }
    }
}
