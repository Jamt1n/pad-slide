// Which release is the newest, as GitHub tells it. No system calls. win/src/release.rs follows the same rules.
import Foundation

struct Release: Equatable {
    let version: String

    /// GitHub forwards the address of the latest release to one that ends in /tag/v0.6. Nil for any other address.
    init?(_ forwarded: URL) {
        let parts = forwarded.pathComponents.suffix(2)
        guard parts.first == "tag", let tag = parts.last, tag.hasPrefix("v"), Self.numbers(String(tag.dropFirst())) != nil else { return nil }
        version = String(tag.dropFirst())
    }

    /// 0.10 is newer than 0.9, and 0.5.0 is the same as 0.5. What is not a version is never newer.
    static func newer(_ a: String, than b: String) -> Bool {
        guard let a = numbers(a), let b = numbers(b) else { return false }
        return b.lexicographicallyPrecedes(a)
    }
    private static func numbers(_ s: String) -> [UInt32]? {
        let parts = s.split(separator: ".", omittingEmptySubsequences: false).map { $0.allSatisfy { ("0"..."9").contains($0) } ? UInt32($0) : nil }
        guard !parts.contains(nil) else { return nil }
        var n = parts.compactMap { $0 }; while n.last == 0 { n.removeLast() }
        return n
    }
}
