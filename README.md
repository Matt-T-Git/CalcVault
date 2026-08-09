# Calc

Personal encrypted calculator vault for iOS. Appears as a normal calculator; long-press **C** to access protected memory.

## Security

- AES-256-GCM encrypted files (CryptoKit)
- Vault master key wrapped with PBKDF2-HMAC-SHA256 (600,000 iterations) + HKDF
- Optional Face ID via Keychain `SecAccessControl` (`.biometryCurrentSet`) — not a boolean `LAContext` gate
- File Protection Complete + excluded from device backups
- Keys wiped from memory when the app backgrounds

## Requirements

- iOS 17+
- Physical device recommended for Face ID / Secure Enclave testing

## Build

```bash
xcodegen generate
open Calc.xcodeproj
```

Select your development team in Signing & Capabilities, then run on a device or simulator.
