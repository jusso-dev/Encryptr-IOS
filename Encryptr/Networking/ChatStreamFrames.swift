import Foundation

/// Frames exchanged over the `/chat/stream` WebSocket. The server tags every
/// frame with a `type` discriminator (serde `tag = "type"`, snake_case) and
/// base64-encodes all binary fields, so these are hand-coded rather than
/// relying on a key strategy for the discriminator.

/// Client → server frames.
enum ClientFrame: Encodable {
    case clientHello(publicKey: String)
    case prompt(ciphertext: String, nonce: String)
    case close

    private enum CodingKeys: String, CodingKey {
        case type
        case publicKey = "public_key"
        case ciphertext
        case nonce
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .clientHello(let publicKey):
            try container.encode("client_hello", forKey: .type)
            try container.encode(publicKey, forKey: .publicKey)
        case .prompt(let ciphertext, let nonce):
            try container.encode("prompt", forKey: .type)
            try container.encode(ciphertext, forKey: .ciphertext)
            try container.encode(nonce, forKey: .nonce)
        case .close:
            try container.encode("close", forKey: .type)
        }
    }
}

/// Server → client frames.
enum ServerFrame: Decodable, Equatable {
    case serverHello(publicKey: String)
    case chunk(ciphertext: String, nonce: String)
    case done
    case error(code: String, message: String)

    private enum CodingKeys: String, CodingKey {
        case type
        case publicKey = "public_key"
        case ciphertext
        case nonce
        case code
        case message
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        switch type {
        case "server_hello":
            self = .serverHello(publicKey: try container.decode(String.self, forKey: .publicKey))
        case "chunk":
            self = .chunk(
                ciphertext: try container.decode(String.self, forKey: .ciphertext),
                nonce: try container.decode(String.self, forKey: .nonce)
            )
        case "done":
            self = .done
        case "error":
            self = .error(
                code: try container.decode(String.self, forKey: .code),
                message: try container.decode(String.self, forKey: .message)
            )
        default:
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Unknown frame type: \(type)")
            )
        }
    }
}
