# Architecture

Encryptr is organised as a Clean Architecture stack with strict, one-directional
dependencies. Inner layers know nothing about outer ones: the domain layer has
no import of CryptoKit, URLSession, SwiftUI, or SwiftData.

```
┌─────────────────────────────────────────────┐
│ Presentation      SwiftUI views              │
│ ViewModels        @Observable, @MainActor    │
├─────────────────────────────────────────────┤
│ Use Cases         SendMessageUseCase, …      │  ← app-specific rules
│ Repositories      protocols (the ENCRYPTION  │
│                   boundary)                   │
├─────────────────────────────────────────────┤
│ Services          providers, auth, queue     │
│ Networking        APIClient, WebSocket, SSE  │
│ Crypto            engine, key stores          │
│ Persistence       SwiftData records          │
└─────────────────────────────────────────────┘
```

## Dependency injection

The single composition root is
[`AppDependencies`](../Encryptr/App/AppDependencies.swift). It is the only place
concrete types meet their collaborators. It is constructed once in
`EncryptrApp.start()` and passed down through the view tree.

- **No singletons.** Nothing reaches for `.shared`. Every dependency is a
  constructor parameter, so every unit can be built with fakes.
- **Protocol seams.** `SecretStore`, `AIProvider`, `MessageRepository`,
  `ConversationRepository`, `DraftRepository`, `AuthRepository`, and
  `ConnectivityObserving` are all protocols. Tests inject in-memory
  implementations (see `EncryptrTests/Support/TestMocks.swift`).
- **Previews & UI tests** use `AppDependencies.preview()`, which wires an
  in-memory SwiftData container and an `InMemorySecretStore` — the real
  Keychain and Secure Enclave are never touched off-device.

## The encryption boundary

Repositories are where plaintext becomes ciphertext. Callers above the
repository work entirely in plaintext `Message`/`Conversation` values;
everything the persistence layer and backend see is an
[`EncryptedPayload`](../Encryptr/Domain/Entities/EncryptedPayload.swift)
(combined AES-GCM nonce + ciphertext + tag, plus a key id for future rotation).

```
Message(content: "secret")          plaintext, in memory only
        │  repository.save
        ▼
seal(content, conversationKey)       AES-256-GCM
        ▼
EncryptedPayload { combined, keyID } the only shape SwiftData stores
```

## Key hierarchy

Three tiers, each wrapping the one below:

```
Secure Enclave P-256 key  (hardware, non-extractable)
        │  ECDH → HKDF
        ▼
Device master key         (AES-256, stored only wrapped)
        │  AES-GCM wrap
        ▼
Per-conversation key      (AES-256, one per conversation)
        │  AES-GCM seal
        ▼
Message / title / draft ciphertext
```

### Master key derivation

[`MasterKeyProvider`](../Encryptr/Crypto/MasterKeyProvider.swift) implements two
paths:

1. **Secure Enclave (production hardware).** The enclave cannot hold raw
   symmetric or Curve25519 keys — it only generates P-256 keys. So on first
   launch it:
   1. generates a P-256 key-agreement key *inside* the enclave,
   2. generates a software ephemeral P-256 key pair,
   3. computes `ECDH(enclaveKey, ephemeralPublic)` → HKDF-SHA256 → 32-byte
      wrapping key,
   4. AES-GCM-wraps a freshly minted master key under that wrapping key and
      stores only the wrapped form plus the ephemeral public key.

   Unwrapping later requires the enclave to repeat the ECDH, so the master key
   is unrecoverable without this physical device.

2. **Keychain fallback (Simulator / no enclave).** The master key is stored
   directly with `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` — never
   synced to iCloud Keychain, never restored to other hardware via backup.

`secureEnclaveAvailable` is injectable, which is exactly how the test suite
exercises the fallback path deterministically.

### Conversation keys

[`ConversationKeyStore`](../Encryptr/Crypto/ConversationKeyStore.swift) issues
one AES-256 key per conversation, lazily on first use, AES-GCM-wrapped by the
master key before it touches the Keychain. Raw conversation keys exist only in
memory. `deleteKey(for:)` is the cryptographic half of "delete conversation":
once the key is gone, the ciphertext is unrecoverable even if the database rows
survive.

## Streaming

AI providers translate their wire formats into a single provider-agnostic event
enum, [`ChatStreamEvent`](../Encryptr/Domain/Entities/ChatStreamEvent.swift)
(`.thinking` / `.token` / `.done`). OpenAI, Anthropic, and Ollama all stream
over HTTP as Server-Sent Events;
[`SSEParser`](../Encryptr/Networking/SSEParser.swift) turns byte streams into
discrete `data:` payloads incrementally, without buffering whole responses. The
UI subscribes to an `AsyncThrowingStream<ChatStreamEvent, Error>` and never
learns which backend produced the tokens.

Adding a provider means implementing `AIProvider` and registering a descriptor
in the `ProviderRegistry` — zero UI changes.

### The Encryptr server provider

[`EncryptrServerProvider`](../Encryptr/Services/Providers/EncryptrServerProvider.swift)
is an `AIProvider` that streams through the backend's `/chat/stream` WebSocket
instead of a model vendor. It gives the app a fully end-to-end-encrypted
*transport* to the server's model egress:

1. **Handshake.** The server sends `server_hello { public_key }` (an ephemeral
   X25519 key). The client generates its own ephemeral X25519 pair, replies
   `client_hello { public_key }`, and both sides run
   [`ClientStreamSession`](../Encryptr/Crypto/ChatStreamCrypto.swift): ECDH →
   HKDF-SHA256 → two direction-separated AES-256-GCM keys.
2. **Prompt.** The `{ messages, model }` payload is JSON-sealed into a
   `prompt { ciphertext, nonce }` frame.
3. **Response.** The server streams `chunk { ciphertext, nonce }` frames
   (decrypted to plaintext tokens) and closes the turn with `done`.

Nonces are strict per-direction counters (`0000_0000 ‖ counter_be`), so a
replayed or reordered frame fails authentication. The wire framing lives in
[`ChatStreamFrames.swift`](../Encryptr/Networking/ChatStreamFrames.swift); the
JWT rides as the `?token=` query parameter because WebSocket upgrades cannot
carry an `Authorization` header. `ChatStreamCryptoTests` proves the derivation
interoperates with the server by re-implementing the server half in Swift.

### Backend sync

[`RemoteSyncService`](../Encryptr/Networking/RemoteSyncAPI.swift) is the typed
client for the REST surface — `/conversations`, `/messages`, `/keys`. Message
upload maps the in-app `EncryptedPayload` (a CryptoKit combined box,
`nonce ‖ ciphertext ‖ tag`) to the server's split
`{ ciphertext, nonce, algorithm, key_id }` representation via `MessageWire`, so
the backend only ever receives opaque ciphertext. On sign-in the app publishes
its Ed25519/X25519 public keys to the server's key directory (`POST /keys`).

> Note: conversation/message bodies are still authored against the local
> SwiftData repositories; wiring `RemoteSyncService` into those repositories for
> full pull/push reconciliation is the remaining integration step (the API
> layer and payload mapping are complete and tested).

## Concurrency

- Swift 6 with `SWIFT_STRICT_CONCURRENCY = complete`.
- Value types are `Sendable`; shared mutable state is isolated in `actor`s
  (`OfflineQueueService`) or on `@MainActor` (view models, `AppDependencies`,
  `ClipboardGuard`).
- No locks in domain code; the one `NSLock` lives in `InMemorySecretStore`,
  which is an `@unchecked Sendable` test/preview helper.

## Offline handling

Messages composed offline are persisted with `.queued` status.
[`OfflineQueueService`](../Encryptr/Services/OfflineQueueService.swift) is an
actor wired to `ConnectivityMonitor.onChange`; when connectivity returns it
coalesces a single flush that promotes queued messages. `SendMessageUseCase`
decides queued-vs-sent up front based on `ConnectivityObserving.isOnline`.

## Threat model

**Protected against**

- Server compromise / a curious backend operator: storage is ciphertext only.
- Device backup exfiltration to other hardware: `ThisDeviceOnly` protection and
  enclave-bound wrapping.
- Casual local inspection: biometric app lock, hidden previews, clipboard
  auto-expiry, no plaintext logging.

**Explicitly out of scope**

- A jailbroken or physically compromised *unlocked* device. In-process
  jailbreak detection ([`JailbreakDetector`](../Encryptr/Services/JailbreakDetector.swift))
  is advisory only — it warns that storage guarantees are weakened. Any
  in-process check can be defeated on a rooted device; pretending otherwise
  would be security theater.
- Malicious AI provider endpoints reading prompts you send them. E2E encryption
  protects *storage and the Encryptr backend*, not the third-party model you
  deliberately send plaintext to.

## Testing strategy

Swift Testing suites target the layers where bugs are expensive:

| Suite | What it proves |
| --- | --- |
| `CryptoEngineTests` | AES-GCM round-trips, fresh nonces, tamper/wrong-key rejection |
| `KeyManagementTests` | master key stability & rotation, conversation key isolation, delete-destroys-key |
| `ProviderTests` | registry lookup, API-key requirement, HTTP status mapping, mock streaming shape |
| `NetworkingTests` | SSE parsing edge cases, `EncryptedPayload` codable |
| `UseCaseTests` | online/offline staging, provider routing, auto-titling, queue flush |
| `APIClientCodingTests` | snake_case ↔ camelCase bridge, RFC 3339 date parsing |
| `ChatStreamCryptoTests` | X25519+HKDF+AES-GCM stream transport interoperates with the server half; replay rejection; nonce layout |
| `ChatStreamFramesTests` | WebSocket frame codec + `MessageWire` ciphertext/nonce split-combine |

The domain layer is tested with in-memory fakes and no simulator dependencies,
so these run fast and deterministically in CI.

## Build tooling

- **XcodeGen** ([`project.yml`](../project.yml)) is the source of truth for the
  project; the `.xcodeproj` is git-ignored so diffs stay reviewable.
- **SwiftLint** ([`.swiftlint.yml`](../.swiftlint.yml)) enforces style in CI.
- **GitHub Actions** ([`.github/workflows/ci.yml`](../.github/workflows/ci.yml))
  generates the project, builds, and runs the test suite on every push and PR.
- **Fastlane** ([`fastlane/Fastfile`](../fastlane/Fastfile)) provides `test`,
  `build`, and `beta` (TestFlight) lanes.
