import Foundation

/// How much free space a transfer needs on the receiving device.
enum TransferStorage {
    /// Staging and the installed copy briefly coexist, so keep 10% headroom.
    static func requiredBytes(forPayload payload: Int64) -> Int64 {
        payload + (payload / 10)
    }

    /// Bytes the person still has to free, or `nil` if there is already room.
    static func bytesToFree(payload: Int64, available: Int64) -> Int64? {
        let shortfall = requiredBytes(forPayload: payload) - available
        return shortfall > 0 ? shortfall : nil
    }
}
