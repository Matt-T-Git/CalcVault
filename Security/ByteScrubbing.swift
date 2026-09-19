import Foundation

extension [UInt8] {
    /// Best-effort scrub of a temporary key buffer.
    ///
    /// `SymmetricKey` zeroes itself on deinit, but the plain byte arrays used
    /// to build one do not. This is best-effort rather than a guarantee: the
    /// optimiser is free to elide a write it can prove is never read, and the
    /// value may already have been copied by `Array`'s own growth.
    mutating func resetBytes() {
        _ = withUnsafeMutableBytes { $0.initializeMemory(as: UInt8.self, repeating: 0) }
    }
}
