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
                try checkUntrustedKeychainItem()
                print("隔离钥匙串的增删改、未授权项静默读取和会话缓存通过。")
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
            for id in (try? store.accountIDs()) ?? [] {
                if let item = try? store.read(id) { try? store.delete(id, revision: item.revision) }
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
        let changed = AccountEntry(id: first.id, revision: UUID(), name: "Updated", username: first.username,
                                   password: nil, totp: nil, status: "封禁")
        try stage("update") { try store.save(changed, replacing: first.revision) }
        do {
            try store.save(first, replacing: first.revision)
            throw CheckFailure(message: "旧版本可以覆盖已更新账号")
        } catch VaultError.changed {}
        let session = UnlockedAccounts(store: store)
        let summaries = try stage("list") { try session.summaries() }
        let item = try session.entry(first.id)
        try expect(item.status == "封禁" && summaries.first?["status"] as? String == "封禁", "状态未正确保存或展示")
        try expect(summaries.count == 1 && item.revision == changed.revision && item.password == nil, "账号更新结果不一致")
        try stage("delete") { try store.delete(changed.id, revision: changed.revision) }
        try expect(try session.entry(first.id).revision == changed.revision, "解锁会话的读取不应重新访问钥匙串")
        let remaining = try session.summaries()
        try expect(remaining.isEmpty, "账号删除后仍可读到")
    }

    private static func checkUntrustedKeychainItem() throws {
        let store = AccountStore(service: "com.pake.a132c54.test.\(UUID().uuidString)")
        let id = UUID()
        let entry = AccountEntry(id: id, revision: UUID(), name: "Untrusted fixture", username: "test@example.invalid",
                                 password: "fixture-value", totp: nil)
        let data = try JSONEncoder().encode(entry)
        let args = ["-s", store.service, "-a", id.uuidString]
        try security(["add-generic-password"] + args + ["-w", String(decoding: data, as: UTF8.self),
                                                       "-T", "", "-T", "/usr/bin/true"])
        defer { try? security(["delete-generic-password"] + args) }
        let session = UnlockedAccounts(store: store)
        let summaries = try session.summaries()
        try expect(summaries.count == 1 && summaries[0]["needsAuthorization"] as? Bool == true,
                   "未经授权的旧记录应作为待授权项显示")
        try expect(summaries[0]["username"] == nil && summaries[0]["password"] == nil,
                   "待授权记录的摘要包含凭证")
        do {
            _ = try session.entry(id)
            throw CheckFailure(message: "未授权的记录可通过会话读取")
        } catch VaultError.authorizationRequired {}
    }

    private static func security(_ arguments: [String]) throws {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        task.arguments = arguments
        task.standardOutput = FileHandle.nullDevice
        try task.run()
        task.waitUntilExit()
        try expect(task.terminationStatus == 0, "隔离测试的钥匙串操作失败（\(task.terminationStatus)）")
    }

    private static func expect(_ condition: Bool, _ message: String) throws {
        guard condition else { throw CheckFailure(message: message) }
    }

    private static func stage<T>(_ operation: String, _ work: () throws -> T) throws -> T {
        do { return try work() }
        catch { throw CheckFailure(message: "\(operation): \(error.localizedDescription)") }
    }
}
