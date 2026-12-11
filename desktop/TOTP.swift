import CryptoKit
import Foundation

struct TOTP: Codable {
    enum Algorithm: String, Codable {
        case sha1 = "SHA1"
        case sha256 = "SHA256"
        case sha512 = "SHA512"
    }

    struct Code {
        let value: String
        let expiresAt: Int64
    }

    let secret: Data
    let algorithm: Algorithm
    let digits: Int
    let period: Int

    init(setup: String) throws {
        let input = setup.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty, input.utf8.count <= 8192 else { throw VaultError.invalidTOTP }
        if input.lowercased().hasPrefix("otpauth:") {
            guard let url = URLComponents(string: input),
                  url.scheme?.lowercased() == "otpauth",
                  url.host?.lowercased() == "totp",
                  url.user == nil, url.password == nil, url.port == nil, url.fragment == nil else {
                throw VaultError.invalidTOTP
            }
            var options: [String: String] = [:]
            for item in url.queryItems ?? [] {
                let key = item.name.lowercased()
                guard ["secret", "algorithm", "digits", "period"].contains(key) else { continue }
                guard options[key] == nil, let value = item.value, !value.isEmpty else {
                    throw VaultError.invalidTOTP
                }
                options[key] = value
            }
            guard let key = options["secret"],
                  let algorithm = Algorithm(rawValue: (options["algorithm"] ?? "SHA1").uppercased()),
                  let digits = Int(options["digits"] ?? "6"), [6, 8].contains(digits),
                  let period = Int(options["period"] ?? "30"), (1...3600).contains(period) else {
                throw VaultError.invalidTOTP
            }
            self.secret = try Self.decodeBase32(key)
            self.algorithm = algorithm
            self.digits = digits
            self.period = period
        } else {
            secret = try Self.decodeBase32(input)
            algorithm = .sha1
            digits = 6
            period = 30
        }
    }

    private static func decodeBase32(_ input: String) throws -> Data {
        let valid = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567".utf8)
        let clean = input.unicodeScalars.filter {
            !CharacterSet.whitespacesAndNewlines.contains($0) && $0.value != 45
        }
        let symbols = Array(String(String.UnicodeScalarView(clean)).utf8)
        let key = symbols.prefix(while: { $0 != 61 })
        let padding = symbols.dropFirst(key.count)
        guard [0, 2, 4, 5, 7].contains(key.count % 8),
              key.count <= 2048,
              padding.allSatisfy({ $0 == 61 }),
              padding.isEmpty || padding.count == (8 - key.count % 8) % 8 else {
            throw VaultError.invalidTOTP
        }
        var bits = 0
        var buffer: UInt16 = 0
        var data = Data()
        for symbol in key {
            let upper = (97...122).contains(symbol) ? symbol - 32 : symbol
            guard let value = valid.firstIndex(of: upper) else { throw VaultError.invalidTOTP }
            buffer = (buffer << 5) | UInt16(value)
            bits += 5
            if bits >= 8 {
                bits -= 8
                data.append(UInt8(buffer >> bits))
                buffer &= (1 << bits) - 1
            }
        }
        guard !data.isEmpty, buffer == 0 else { throw VaultError.invalidTOTP }
        return data
    }

    func code(at date: Date = Date()) throws -> Code {
        guard !secret.isEmpty, [6, 8].contains(digits), (1...3600).contains(period),
              date.timeIntervalSince1970 >= 0 else { throw VaultError.invalidTOTP }
        let seconds = Int64(date.timeIntervalSince1970)
        let interval = Int64(period)
        var counter = UInt64(seconds / interval).bigEndian
        let message = withUnsafeBytes(of: &counter) { Data($0) }
        let key = SymmetricKey(data: secret)
        let digest: [UInt8]
        switch algorithm {
        case .sha1: digest = Array(HMAC<Insecure.SHA1>.authenticationCode(for: message, using: key))
        case .sha256: digest = Array(HMAC<SHA256>.authenticationCode(for: message, using: key))
        case .sha512: digest = Array(HMAC<SHA512>.authenticationCode(for: message, using: key))
        }
        let offset = Int(digest[digest.count - 1] & 15)
        let binary = digest[offset..<(offset + 4)].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        let divisor: UInt32 = digits == 6 ? 1_000_000 : 100_000_000
        let value = String((binary & 0x7fffffff) % divisor)
        return Code(value: String(repeating: "0", count: digits - value.count) + value,
                    expiresAt: seconds - seconds % interval + interval)
    }
}
