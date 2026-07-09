<div align="center">

# 🔐 Encryptr

**A privacy-first, end-to-end encrypted AI chat client for iPhone & iPad.**

Built natively in SwiftUI with Swift 6 strict concurrency, hardware-backed
cryptography, and Clean Architecture.

[![CI](https://github.com/justinmiddler/Encryptr-IOS/actions/workflows/ci.yml/badge.svg)](https://github.com/justinmiddler/Encryptr-IOS/actions/workflows/ci.yml)
![Swift 6](https://img.shields.io/badge/Swift-6.0-orange.svg)
![Platform](https://img.shields.io/badge/platform-iOS%2017%2B-lightgrey.svg)
![License](https://img.shields.io/badge/license-MIT-blue.svg)

</div>

---

## Why Encryptr

Most AI chat apps store your conversations in plaintext on someone else's
server. Encryptr flips that: **conversations are encrypted on-device before
they are ever persisted or transmitted, and private key material never leaves
the device.** The backend only ever sees ciphertext.

It is also a showcase of how a production-grade Apple app is put together —
strict concurrency, dependency injection, no singletons, and a test suite that
exercises the cryptography and domain logic directly.

## Highlights

- **User owns the keys.** Ed25519 identity + X25519 encryption keypairs minted
  on first launch and stored as `ThisDeviceOnly` Keychain items. The device
  master key is Secure Enclave-wrapped when available, with a `ThisDeviceOnly`
  Keychain fallback.
- **Per-conversation AES-256-GCM.** Every conversation gets its own symmetric
  key, wrapped by a hardware-derived device master key. Deleting a
  conversation destroys its key — the ciphertext becomes permanently
  unreadable.
- **Provider-agnostic AI.** OpenAI, Anthropic, and Ollama adapters behind one
  `AIProvider` protocol. The UI never knows which model produced a token.
  Adding a provider is one file.
- **Real-time streaming.** Token-by-token rendering with markdown, syntax
  highlighting, and graceful reconnect.
- **Defense in depth.** Biometric app lock, clipboard auto-expiry, certificate
  pinning, jailbreak advisory, and a secure logger that never emits plaintext.
- **Offline-tolerant.** Messages composed offline queue locally and remain
  available when connectivity returns.

## Screenshots

> _Add screenshots to `docs/screenshots/` and reference them here._

| Conversations | Chat | Settings |
| --- | --- | --- |
| _tbd_ | _tbd_ | _tbd_ |

## Architecture

Clean Architecture with unidirectional dependencies. Nothing above the service
layer knows about CryptoKit, URLSession, or SwiftData.

```
Presentation (SwiftUI Views)
   ↓
ViewModels (@Observable)
   ↓
Use Cases (SendMessageUseCase, ConversationUseCases)
   ↓
Repositories (protocols)  ← encryption boundary
   ↓
Services / Networking / Crypto / Persistence
```

Every collaborator is injected from a single composition root
([`AppDependencies`](Encryptr/App/AppDependencies.swift)). There are **no
global singletons** — the graph is built once and handed down, which is what
makes the domain layer trivially testable.

See [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) for the full write-up,
including the key-wrapping scheme and the threat model.

## Tech stack

| Area | Choices |
| --- | --- |
| Language | Swift 6, strict concurrency (`complete`) |
| UI | SwiftUI, Observation, `NavigationStack`, async/await |
| Crypto | CryptoKit, Secure Enclave, Keychain, LocalAuthentication |
| Networking | URLSession, SSE streaming, certificate pinning |
| Storage | SwiftData (ciphertext payloads only) |
| Testing | Swift Testing |
| Tooling | XcodeGen, SwiftLint, Fastlane, GitHub Actions |

## Getting started

The Xcode project is generated from [`project.yml`](project.yml) by
[XcodeGen](https://github.com/yonaskolb/XcodeGen) — the `.xcodeproj` is
intentionally git-ignored so the source of truth stays reviewable.

```bash
# Prerequisites: Xcode 26+, and XcodeGen
brew install xcodegen

# Generate the project and open it
xcodegen generate
open Encryptr.xcodeproj
```

Run without any API keys: the bundled **Demo (Offline)** provider streams a
canned response so the full UI works out of the box. Add real keys in
**Settings → Developer**; they are stored in the Keychain, never in
`UserDefaults` or the binary.

### Tests

```bash
xcodegen generate
xcodebuild test \
  -project Encryptr.xcodeproj \
  -scheme Encryptr \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

Or with Fastlane: `fastlane test`.

## Security model in one paragraph

On first launch the app derives a device **master key**. On hardware with a
Secure Enclave, a P-256 key-agreement key is generated *inside* the enclave;
ECDH against a stored ephemeral public key feeds HKDF to produce a wrapping
key, and the master key is stored only in AES-GCM-wrapped form. Unwrapping
requires the enclave to repeat the ECDH, so the master key cannot be recovered
off-device. Each conversation key is AES-GCM-wrapped by the master key. Message
content is AES-256-GCM sealed with its conversation key before it reaches
SwiftData or the network. See [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md).

## Roadmap

Passkeys · App Attest · shared encrypted conversations · multi-device sync ·
local LLM mode · Apple Intelligence integration.

## License

MIT — see [`LICENSE`](LICENSE).
