import Foundation
import UIKit

/// Best-effort jailbreak heuristics. Detection here is advisory — the app
/// warns the user that key storage guarantees are weakened, nothing more.
/// (A jailbroken device can defeat any in-process check; pretending
/// otherwise would be security theater.)
struct JailbreakDetector: Sendable {
    var isLikelyJailbroken: Bool {
        #if targetEnvironment(simulator)
        return false
        #else
        return hasSuspiciousFiles || canWriteOutsideSandbox || canOpenSuspiciousScheme
        #endif
    }

    private var hasSuspiciousFiles: Bool {
        let paths = [
            "/Applications/Cydia.app",
            "/Library/MobileSubstrate/MobileSubstrate.dylib",
            "/bin/bash",
            "/usr/sbin/sshd",
            "/etc/apt",
            "/private/var/lib/apt/",
        ]
        return paths.contains(where: FileManager.default.fileExists(atPath:))
    }

    private var canWriteOutsideSandbox: Bool {
        let path = "/private/encryptr_jb_check_\(UUID().uuidString)"
        do {
            try "x".write(toFile: path, atomically: true, encoding: .utf8)
            try? FileManager.default.removeItem(atPath: path)
            return true
        } catch {
            return false
        }
    }

    private var canOpenSuspiciousScheme: Bool {
        guard let url = URL(string: "cydia://package/com.example.package") else { return false }
        return MainActor.assumeIsolated {
            UIApplication.shared.canOpenURL(url)
        }
    }
}
