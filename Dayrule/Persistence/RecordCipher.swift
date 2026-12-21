import Foundation

/// Encrypt/decrypt entity JSON for local GRDB rows (AAD = collection/id).
protocol RecordCipher: Sendable {
    func encrypt(recordId: String, jsonUTF8: [UInt8]) async throws -> EnvelopeB64
    func decrypt(recordId: String, envelope: EnvelopeB64) async throws -> [UInt8]
    /// One isolation hop for a whole vault load / persist, not one hop per row.
    func encryptAll(_ records: [(recordId: String, jsonUTF8: [UInt8])]) async throws -> [EnvelopeB64]
    func decryptAll(_ records: [(recordId: String, envelope: EnvelopeB64)]) async throws -> [[UInt8]]
}

extension RecordCipher {
    func encryptAll(_ records: [(recordId: String, jsonUTF8: [UInt8])]) async throws -> [EnvelopeB64] {
        var out: [EnvelopeB64] = []
        out.reserveCapacity(records.count)
        for record in records {
            out.append(try await encrypt(recordId: record.recordId, jsonUTF8: record.jsonUTF8))
        }
        return out
    }

    func decryptAll(_ records: [(recordId: String, envelope: EnvelopeB64)]) async throws -> [[UInt8]] {
        var out: [[UInt8]] = []
        out.reserveCapacity(records.count)
        for record in records {
            out.append(try await decrypt(recordId: record.recordId, envelope: record.envelope))
        }
        return out
    }
}

/// Test double: stores plaintext as base64 ciphertext (not for production).
struct PassthroughCipher: RecordCipher {
    func encrypt(recordId: String, jsonUTF8: [UInt8]) async throws -> EnvelopeB64 {
        EnvelopeB64(
            alg: CryptoConstants.alg,
            keyId: 1,
            nonce: Base64Std.encode([UInt8](repeating: 0, count: 24)),
            ciphertext: Base64Std.encode(jsonUTF8)
        )
    }

    func decrypt(recordId: String, envelope: EnvelopeB64) async throws -> [UInt8] {
        try Base64Std.decode(envelope.ciphertext)
    }
}
