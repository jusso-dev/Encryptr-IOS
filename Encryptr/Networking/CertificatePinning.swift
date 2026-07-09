import CryptoKit
import Foundation

/// SPKI (public key) pinning. Pinning the SubjectPublicKeyInfo hash instead
/// of the leaf certificate survives routine certificate renewals as long as
/// the key pair is reused.
///
/// Pins apply only to hosts listed in `pinnedHosts`; third-party AI provider
/// hosts (user-configurable) fall back to standard system trust evaluation.
final class PinningSessionDelegate: NSObject, URLSessionDelegate, @unchecked Sendable {
    /// host → set of base64-encoded SHA-256 SPKI hashes.
    private let pinnedHosts: [String: Set<String>]

    init(pinnedHosts: [String: Set<String>]) {
        self.pinnedHosts = pinnedHosts
    }

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust
        else {
            completionHandler(.performDefaultHandling, nil)
            return
        }

        let host = challenge.protectionSpace.host
        guard let expectedPins = pinnedHosts[host] else {
            // Unpinned host: system trust only.
            completionHandler(.performDefaultHandling, nil)
            return
        }

        // System trust must pass first — pinning narrows trust, never widens it.
        var error: CFError?
        guard SecTrustEvaluateWithError(trust, &error) else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }

        guard let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate] else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }

        for certificate in chain {
            if let key = SecCertificateCopyKey(certificate),
               let keyData = SecKeyCopyExternalRepresentation(key, nil) as Data?,
               let attributes = SecKeyCopyAttributes(key) as? [CFString: Any] {
                let spki = Self.spkiData(keyData: keyData, attributes: attributes)
                let hash = Data(SHA256.hash(data: spki)).base64EncodedString()
                if expectedPins.contains(hash) {
                    completionHandler(.useCredential, URLCredential(trust: trust))
                    return
                }
            }
        }
        completionHandler(.cancelAuthenticationChallenge, nil)
    }

    /// Rebuilds DER SubjectPublicKeyInfo by prefixing the appropriate
    /// algorithm header to the raw key bytes.
    private static func spkiData(keyData: Data, attributes: [CFString: Any]) -> Data {
        let keyType = attributes[kSecAttrKeyType] as? String ?? ""
        let keySize = attributes[kSecAttrKeySizeInBits] as? Int ?? 0
        let rsa = kSecAttrKeyTypeRSA as String
        let ec = kSecAttrKeyTypeECSECPrimeRandom as String

        let header: [UInt8]
        if keyType == rsa && keySize == 2048 {
            header = [
                0x30, 0x82, 0x01, 0x22, 0x30, 0x0d, 0x06, 0x09, 0x2a, 0x86,
                0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x01, 0x05, 0x00, 0x03,
                0x82, 0x01, 0x0f, 0x00,
            ]
        } else if keyType == rsa && keySize == 4096 {
            header = [
                0x30, 0x82, 0x02, 0x22, 0x30, 0x0d, 0x06, 0x09, 0x2a, 0x86,
                0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x01, 0x05, 0x00, 0x03,
                0x82, 0x02, 0x0f, 0x00,
            ]
        } else if keyType == ec && keySize == 256 {
            header = [
                0x30, 0x59, 0x30, 0x13, 0x06, 0x07, 0x2a, 0x86, 0x48, 0xce,
                0x3d, 0x02, 0x01, 0x06, 0x08, 0x2a, 0x86, 0x48, 0xce, 0x3d,
                0x03, 0x01, 0x07, 0x03, 0x42, 0x00,
            ]
        } else if keyType == ec && keySize == 384 {
            header = [
                0x30, 0x76, 0x30, 0x10, 0x06, 0x07, 0x2a, 0x86, 0x48, 0xce,
                0x3d, 0x02, 0x01, 0x06, 0x05, 0x2b, 0x81, 0x04, 0x00, 0x22,
                0x03, 0x62, 0x00,
            ]
        } else {
            header = []
        }
        return Data(header) + keyData
    }
}

enum SessionFactory {
    /// Session for Encryptr backend traffic: pinned, no local cache of
    /// responses (they contain ciphertext anyway, but belt and braces).
    static func makePinnedSession(pinnedHosts: [String: Set<String>]) -> URLSession {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.waitsForConnectivity = false
        return URLSession(
            configuration: configuration,
            delegate: PinningSessionDelegate(pinnedHosts: pinnedHosts),
            delegateQueue: nil
        )
    }

    /// Session for third-party AI providers (hosts are user-configurable,
    /// so pinning is not applicable). Still cache-less.
    static func makeProviderSession() -> URLSession {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 120
        return URLSession(configuration: configuration)
    }
}
