import CryptoKit
import Foundation

/// How both ends prove they hold the same key without showing it, and the cipher they talk with afterwards.
///
///     app  -> Moth   random A
///     Moth -> app    random B, HMAC(key, "moth" A B)
///     app  -> Moth   HMAC(key, "app" A B)
///
/// The app checks Moth first, and sends nothing about itself before that: another app listening on the port learns
/// that something knocked, and no more. Both randoms are fresh, so an old conversation can't be replayed.
public struct Handshake: Sendable {
    public enum Side: String, Sendable { case moth, app }

    static let size = 32
    private let key: SymmetricKey
    private let both: Data

    public static func random() -> Data { SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) } }

    /// nil if the other side's random isn't one.
    public init?(key: Data, app: Data, moth: Data) {
        guard key.count == LinkKey.size, app.count == Self.size, moth.count == Self.size, app != moth else { return nil }
        self.key = SymmetricKey(data: key)
        both = app + moth
    }

    public func proof(of side: Side) -> Data {
        Data(HMAC<SHA256>.authenticationCode(for: Data("moth link 1 \(side.rawValue) ".utf8) + both, using: key))
    }

    public func accepts(_ proof: Data, from side: Side) -> Bool {
        HMAC<SHA256>.isValidAuthenticationCode(proof, authenticating: Data("moth link 1 \(side.rawValue) ".utf8) + both, using: key)
    }

    /// A cipher for what `side` sends. Each conversation has its own key.
    public func seal(from side: Side) -> Seal {
        Seal(key: HKDF<SHA256>.deriveKey(
            inputKeyMaterial: key, salt: both, info: Data("moth link 1 data \(side.rawValue)".utf8), outputByteCount: 32
        ))
    }
}

/// Encrypts or decrypts frames in order. A frame that's changed, missing, repeated or out of place doesn't open.
public struct Seal: Sendable {
    private let key: SymmetricKey
    private var count: UInt64 = 0

    init(key: SymmetricKey) { self.key = key }

    private mutating func nonce() throws -> ChaChaPoly.Nonce {
        defer { count += 1 }
        return try ChaChaPoly.Nonce(data: Data(count: 4) + withUnsafeBytes(of: count.bigEndian) { Data($0) })
    }

    public mutating func close(_ data: Data) throws -> Data {
        let box = try ChaChaPoly.seal(data, using: key, nonce: nonce())
        return Data(box.ciphertext) + Data(box.tag)
    }

    public mutating func open(_ data: Data) throws -> Data {
        guard data.count >= 16 else { throw LinkError.broken }
        return try ChaChaPoly.open(
            ChaChaPoly.SealedBox(nonce: nonce(), ciphertext: data.dropLast(16), tag: data.suffix(16)), using: key
        )
    }
}

public enum LinkError: Error, Sendable { case closed, broken, stranger, tooBig, timeout }
