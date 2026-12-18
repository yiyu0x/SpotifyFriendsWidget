import Foundation
import CryptoKit

enum SpotifyTOTP {
    /// Transforms Spotify's XOR-obfuscated cipher byte array into the secret bytes used for HMAC-SHA1 TOTP.
    static func deriveSecretBytes(from cipherBytes: [Int]) -> Data {
        let transformedString = cipherBytes.enumerated().map { index, value in
            String(value ^ ((index % 33) + 9))
        }.joined()
        return Data(transformedString.utf8)
    }

    /// Generates a 6-digit RFC 6238 TOTP code (HMAC-SHA1, 30-second step).
    static func generateCode(secretBytes: Data, unixTimestampSeconds: TimeInterval, period: Int = 30, digits: Int = 6) -> String {
        let counter = UInt64(floor(unixTimestampSeconds / Double(period)))
        var bigEndianCounter = counter.bigEndian
        let counterData = Data(bytes: &bigEndianCounter, count: MemoryLayout<UInt64>.size)

        let key = SymmetricKey(data: secretBytes)
        let mac = HMAC<Insecure.SHA1>.authenticationCode(for: counterData, using: key)
        let hash = Array(mac)

        let offset = Int(hash[hash.count - 1] & 0x0f)
        let truncatedHash =
            (UInt32(hash[offset] & 0x7f) << 24) |
            (UInt32(hash[offset + 1]) << 16) |
            (UInt32(hash[offset + 2]) << 8) |
            UInt32(hash[offset + 3])

        let modulus = UInt32(pow(10.0, Double(digits)))
        let code = truncatedHash % modulus
        return String(format: "%0*u", digits, code)
    }
}
