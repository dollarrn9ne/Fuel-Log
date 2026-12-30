import Foundation
import CryptoKit

/// Closes a borrower's fill-up so that only someone with the share link can
/// read it. The relay and the public database get an address and a locked
/// box; both are made from the link's token, which is never sent to either.
///
/// Changing anything here makes links that are already out there unreadable.
public enum SharedLoggingSeal {
    /// Starts the `notes` of a sealed submission, the one free-text field the
    /// relay and the database already have.
    static let prefix = "sealed2:"

    private static func derive(_ purpose: String, from token: UUID, bytes: Int) -> SymmetricKey {
        let secret = withUnsafeBytes(of: token.uuid) { SymmetricKey(data: Data($0)) }
        return HKDF<SHA256>.deriveKey(inputKeyMaterial: secret, salt: Data("Fuel Log share link".utf8), info: Data(purpose.utf8), outputByteCount: bytes)
    }

    /// Where submissions for a link are kept. Doesn't lead back to the token.
    public static func address(for token: UUID) -> UUID {
        let bytes = derive("address", from: token, bytes: 16).withUnsafeBytes { Array($0) }
        return NSUUID(uuidBytes: bytes) as UUID
    }

    static func seal(_ payload: FuelSubmissionPayload) throws -> String {
        let box = try AES.GCM.seal(JSONEncoder().encode(payload), using: derive("contents", from: payload.token, bytes: 32))
        guard let combined = box.combined else { throw CocoaError(.coderInvalidValue) }
        return prefix + combined.base64EncodedString()
    }

    /// Nil when it was sealed for another link or changed on the way.
    static func open(_ sealed: String, token: UUID) -> FuelSubmissionPayload? {
        guard sealed.hasPrefix(prefix), let data = Data(base64Encoded: String(sealed.dropFirst(prefix.count))),
              let box = try? AES.GCM.SealedBox(combined: data),
              let contents = try? AES.GCM.open(box, using: derive("contents", from: token, bytes: 32)),
              let payload = try? JSONDecoder().decode(FuelSubmissionPayload.self, from: contents), payload.token == token else { return nil }
        return payload
    }
}
