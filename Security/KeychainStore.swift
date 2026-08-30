import Foundation
import Security
import LocalAuthentication
import CryptoKit

/// Background actor for all SecItem* calls — never invoke from MainActor.
actor KeychainStore {
    static let shared = KeychainStore()

    private let service = "com.filesafe.calc.vault"
    private let biometricAccount = "vmk.biometric"
    private let seBlobAccount = "se.keyagreement.blob"

    func saveBiometricWrappedVMK(_ data: Data) throws {
        var error: Unmanaged<CFError>?
        guard let access = SecAccessControlCreateWithFlags(
            nil,
            kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly,
            [.biometryCurrentSet],
            &error
        ) else {
            let reason = error?.takeRetainedValue().localizedDescription ?? "unsupported access control"
            throw SecurityError.accessControlCreationFailed(reason)
        }

        // kSecAttrAccessControl already encodes the protection class
        // (WhenPasscodeSetThisDeviceOnly); passing kSecAttrAccessible alongside it
        // returns errSecParam.
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: biometricAccount,
            kSecValueData as String: data,
            kSecAttrAccessControl as String: access
        ]

        let status = SecItemAdd(query as CFDictionary, nil)
        if status == errSecDuplicateItem {
            let identity: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: biometricAccount
            ]
            let updateStatus = SecItemUpdate(
                identity as CFDictionary,
                [kSecValueData as String: data] as CFDictionary
            )
            guard updateStatus == errSecSuccess else {
                throw SecurityError.keychain(updateStatus)
            }
        } else if status != errSecSuccess {
            throw SecurityError.keychain(status)
        }
    }

    func loadBiometricWrappedVMK(context: LAContext? = nil) throws -> Data {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: biometricAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        if let context {
            query[kSecUseAuthenticationContext as String] = context
        }

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)

        switch status {
        case errSecSuccess:
            guard let data = item as? Data else { throw SecurityError.keychain(errSecDecode) }
            return data
        case errSecItemNotFound:
            throw SecurityError.biometricsNotEnabled
        case errSecInteractionNotAllowed:
            throw SecurityError.keychain(status)
        case errSecUserCanceled:
            throw SecurityError.biometricsCancelled
        case errSecAuthFailed:
            throw SecurityError.biometricsFailed
        default:
            throw SecurityError.keychain(status)
        }
    }

    func deleteBiometricWrappedVMK() throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: biometricAccount
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw SecurityError.keychain(status)
        }
    }

    func hasBiometricWrappedVMK() -> Bool {
        let context = LAContext()
        context.interactionNotAllowed = true

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: biometricAccount,
            kSecReturnData as String: false,
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecUseAuthenticationContext as String: context
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        // errSecInteractionNotAllowed means item exists but needs auth
        return status == errSecSuccess || status == errSecInteractionNotAllowed || status == errSecAuthFailed
    }

    func saveSEKeyBlob(_ data: Data) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: seBlobAccount,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly,
            kSecValueData as String: data
        ]
        let status = SecItemAdd(query as CFDictionary, nil)
        if status == errSecDuplicateItem {
            let identity: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: seBlobAccount
            ]
            let updateStatus = SecItemUpdate(
                identity as CFDictionary,
                [kSecValueData as String: data] as CFDictionary
            )
            guard updateStatus == errSecSuccess else {
                throw SecurityError.keychain(updateStatus)
            }
        } else if status != errSecSuccess {
            throw SecurityError.keychain(status)
        }
    }

    func loadSEKeyBlob() throws -> Data {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: seBlobAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        switch status {
        case errSecSuccess:
            guard let data = item as? Data else { throw SecurityError.keychain(errSecDecode) }
            return data
        case errSecItemNotFound:
            throw SecurityError.secureEnclaveUnavailable
        default:
            throw SecurityError.keychain(status)
        }
    }

    func deleteSEKeyBlob() throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: seBlobAccount
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw SecurityError.keychain(status)
        }
    }

    /// Wipe all vault-related keychain items (first-launch orphan cleanup / factory reset).
    func wipeAll() throws {
        try deleteBiometricWrappedVMK()
        try deleteSEKeyBlob()
    }
}
