import Foundation

private struct CheckFailure: Error {
    let message: String
}

@main
struct VaultChecks {
    static func main() {
        do {
            try checkTOTP()
            print("TOTP RFC 6238 公开向量、周期边界和设置校验通过。")
            if CommandLine.arguments.contains("--keychain") {
                try checkKeychain()
                print("隔离服务的钥匙串增删改、版本保护和解锁会话验证通过。")
            }
        } catch {
            print(error)
            exit(1)
        }
    }

    private static func checkTOTP() throws {
        let keys = [
            ("SHA1", "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ"),
            ("SHA256", "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQGEZA===="),
            ("SHA512", String(repeating: "GEZDGNBVGY3TQOJQ", count: 6) + "GEZDGNA=")
        ]
        let vectors: [(TimeInterval, [String])] = [
            (59, ["94287082", "46119246", "90693936"]),
            (1_111_111_109, ["07081804", "68084774", "25091201"]),
            (1_111_111_111, ["14050471", "67062674", "99943326"]),
            (1_234_567_890, ["89005924", "91819424", "93441116"]),
            (2_000_000_000, ["69279037", "90698825", "38618901"]),
            (20_000_000_000, ["65353130", "77737706", "47863826"])
        ]
        for (index, key) in keys.enumerated() {
            let (algorithm, secret) = key
            let totp = try TOTP(setup: "otpauth://totp/Test?secret=\(secret)&algorithm=\(algorithm)&digits=8")
            for (second, expected) in vectors {
                let actual = try totp.code(at: Date(timeIntervalSince1970: second))
                try expect(actual.value == expected[index], "RFC 测试向量不匹配 · \(algorithm) / \(second)")
            }
        }
        let plain = try TOTP(setup: "gez dgnbv-gy3tqojq gezdgnbvgy3tqojq")
        let sixDigits = try plain.code(at: Date(timeIntervalSince1970: 59))
        try expect(sixDigits.value == "287082" && sixDigits.expiresAt == 60, "默认六位数或周期边界不正确")
        let custom = try TOTP(setup: "otpauth://totp/Test?secret=\(keys[0].1)&period=60")
        let sixtySeconds = try custom.code(at: Date(timeIntervalSince1970: 60))
        try expect(sixtySeconds.value == sixDigits.value && sixtySeconds.expiresAt == 120, "自定义周期不正确")
        for invalid in ["A", "MZ======", "MY==", "otpauth://hotp/Test?secret=AAAA", "otpauth://totp/Test?secret=AAAA&secret=AAAA", "otpauth://totp/Test?secret=AAAA&period=0"] {
            do {
                _ = try TOTP(setup: invalid)
                throw CheckFailure(message: "错误的 2FA 设置被接受")
            } catch VaultError.invalidTOTP {}
        }
    }

    private static func checkKeychain() throws {
        let store = AccountStore(service: "com.pake.a132c54.test.\(UUID().uuidString)")
        defer {
            if let items = try? store.list() {
                for item in items { try? store.delete(item.id, revision: item.revision) }
            }
        }
        let totp = try TOTP(setup: "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ")
        let first = AccountEntry(id: UUID(), revision: UUID(), name: "Test", username: "test@example.invalid",
                                 password: "workbench-test-value", totp: totp)
        try stage("add") { try store.save(first) }
        let persisted = try stage("read") { try store.read(first.id) }
        try expect(persisted.status == nil, "旧账号应允许缺少状态")
        try expect(persisted.password == first.password && persisted.totp?.secret == totp.secret, "钥匙串保存结果不一致")
        try expect(persisted.summary["password"] == nil && persisted.summary["totp"] == nil, "账号摘要包含凭证")
        let session = try UnlockedAccounts(store: store)
        let changed = AccountEntry(id: first.id, revision: UUID(), name: "Updated", username: first.username,
                                   password: nil, totp: nil, status: "封禁")
        try stage("update") { try session.save(changed, replacing: first.revision) }
        try expect(try session.entry(first.id).status == "封禁", "会话没有反映保存的状态")
        do {
            try store.save(first, replacing: first.revision)
            throw CheckFailure(message: "旧版本可以覆盖已更新账号")
        } catch VaultError.changed {}
        let items = try stage("list") { try store.list() }
        try expect(items.first?.status == "封禁" && items.first?.summary["status"] as? String == "封禁", "状态未正确保存或展示")
        try expect(items.count == 1 && items[0].revision == changed.revision && items[0].password == nil, "账号更新结果不一致")
        let unlocked = try UnlockedAccounts(store: store)
        try stage("delete") { try session.delete(changed.id, revision: changed.revision) }
        try expect(session.summaries.isEmpty, "删除后仍在会话列表中")
        try expect(try unlocked.entry(changed.id).status == "封禁", "会话读取不应再次访问钥匙串")
        let remaining = try store.list()
        try expect(remaining.isEmpty, "账号删除后仍可读到")
    }

    private static func expect(_ condition: Bool, _ message: String) throws {
        guard condition else { throw CheckFailure(message: message) }
    }

    private static func stage<T>(_ operation: String, _ work: () throws -> T) throws -> T {
        do { return try work() }
        catch { throw CheckFailure(message: "\(operation): \(error.localizedDescription)") }
    }
}
