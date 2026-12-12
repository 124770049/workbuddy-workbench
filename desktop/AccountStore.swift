import Foundation
import Security

enum VaultError: LocalizedError {
    case invalidRequest, invalidAccount, invalidTOTP, invalidQR, noPassword, noTOTP
    case locked, authentication, authorizationRequired, busy, changed, keychain(OSStatus)

    var errorDescription: String? {
        switch self {
        case .invalidRequest: return "账号管理请求无效。"
        case .invalidAccount: return "请检查账号名称、登录账号和字段长度。"
        case .invalidTOTP: return "请输入有效的 Base32 设置密钥或 otpauth://totp 链接。"
        case .invalidQR: return "未在图片中识别到一个有效的 TOTP 设置二维码。"
        case .noPassword: return "此账号没有保存密码。"
        case .noTOTP: return "此账号没有配置 2FA。"
        case .locked: return "账号库已锁定，请重新解锁。"
        case .authentication: return "系统验证未完成，账号库保持锁定。"
        case .authorizationRequired: return "请先点击「授权访问」打开此账号。"
        case .busy: return "正在处理另一项账号操作。"
        case .changed: return "此账号已变更，请刷新列表后重试。"
        case .keychain(let status):
            if [errSecAuthFailed, errSecUserCanceled, errSecInteractionNotAllowed].contains(status) {
                return "macOS 未授权访问此钥匙串记录。可重试，并在系统提示时允许 Workbench 访问。"
            }
            return "钥匙串操作失败（系统错误 \(status)）。"
        }
    }
}

struct AccountEntry: Codable {
    let id: UUID
    let revision: UUID
    let name: String
    let username: String
    let password: String?
    let totp: TOTP?
    var status: String? = nil

    var summary: [String: Any] {
        [
            "id": id.uuidString,
            "revision": revision.uuidString,
            "name": name,
            "username": username,
            "status": status ?? "",
            "hasPassword": password != nil,
            "hasTOTP": totp != nil
        ]
    }
}

struct AccountStore {
    let service: String

    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service
        ]
    }

    func accountIDs() throws -> [UUID] {
        var match = query
        match[kSecMatchLimit as String] = kSecMatchLimitAll
        match[kSecReturnAttributes as String] = true
        let (status, result) = try copyMatching(match, allowPrompt: false)
        if status == errSecItemNotFound { return [] }
        try check(status)
        guard let items = result as? [[String: Any]] else { throw VaultError.keychain(errSecDecode) }
        return try items.map { attributes in
            guard let account = attributes[kSecAttrAccount as String] as? String,
                  let id = UUID(uuidString: account) else { throw VaultError.keychain(errSecDecode) }
            return id
        }
    }

    func read(_ id: UUID, allowPrompt: Bool = false) throws -> AccountEntry {
        var match = query
        match[kSecAttrAccount as String] = id.uuidString
        match[kSecMatchLimit as String] = kSecMatchLimitOne
        match[kSecReturnData as String] = true
        let (status, result) = try copyMatching(match, allowPrompt: allowPrompt)
        if status == errSecItemNotFound { throw VaultError.changed }
        if !allowPrompt && [errSecInteractionNotAllowed, errSecAuthFailed].contains(status) {
            throw VaultError.authorizationRequired
        }
        try check(status)
        guard let data = result as? Data else { throw VaultError.keychain(errSecDecode) }
        return try JSONDecoder().decode(AccountEntry.self, from: data)
    }

    private func copyMatching(_ match: [String: Any], allowPrompt: Bool) throws -> (OSStatus, CFTypeRef?) {
        // Legacy file-based keychain ACLs can ignore per-query authentication UI options.
        // The vault serializes calls and restores this process's interaction setting immediately.
        var previous: DarwinBoolean = true
        if !allowPrompt {
            try check(SecKeychainGetUserInteractionAllowed(&previous))
            try check(SecKeychainSetUserInteractionAllowed(false))
        }
        defer {
            if !allowPrompt { SecKeychainSetUserInteractionAllowed(previous.boolValue) }
        }
        var result: CFTypeRef?
        let status = SecItemCopyMatching(match as CFDictionary, &result)
        return (status, result)
    }

    func save(_ entry: AccountEntry, replacing revision: UUID? = nil) throws {
        var match = query
        match[kSecAttrAccount as String] = entry.id.uuidString
        let contents: [String: Any] = [
            kSecAttrGeneric as String: Data(entry.revision.uuidString.utf8),
            kSecValueData as String: try JSONEncoder().encode(entry)
        ]
        if let revision {
            match[kSecAttrGeneric as String] = Data(revision.uuidString.utf8)
            let status = SecItemUpdate(match as CFDictionary, contents as CFDictionary)
            if status == errSecItemNotFound { throw VaultError.changed }
            try check(status)
        } else {
            match.merge(contents) { _, new in new }
            match[kSecAttrLabel as String] = "WorkBuddy 工作台账号"
            try check(SecItemAdd(match as CFDictionary, nil))
        }
    }

    func delete(_ id: UUID, revision: UUID) throws {
        var match = query
        match[kSecAttrAccount as String] = id.uuidString
        match[kSecAttrGeneric as String] = Data(revision.uuidString.utf8)
        let status = SecItemDelete(match as CFDictionary)
        if status == errSecItemNotFound { throw VaultError.changed }
        try check(status)
    }

    private func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else { throw VaultError.keychain(status) }
    }
}

// Only the native, authenticated session holds the records. The WebView receives summaries.
final class UnlockedAccounts {
    private let store: AccountStore
    private var entries: [UUID: AccountEntry] = [:]

    init(store: AccountStore) { self.store = store }

    func summaries() throws -> [[String: Any]] {
        let ids = Set(try store.accountIDs())
        entries = entries.filter { ids.contains($0.key) }
        var pending: [[String: Any]] = []
        for id in ids.sorted(by: { $0.uuidString < $1.uuidString }) where entries[id] == nil {
            do {
                entries[id] = try store.read(id)
            } catch VaultError.authorizationRequired {
                pending.append(["id": id.uuidString, "name": "待授权账号 \(pending.count + 1)", "needsAuthorization": true])
            } catch VaultError.changed {
                continue
            }
        }
        return entries.values.sorted {
            ($0.name + $0.username).localizedStandardCompare($1.name + $1.username) == .orderedAscending
        }.map(\.summary) + pending
    }

    func authorize(_ id: UUID) throws -> AccountEntry {
        if let entry = entries[id] { return entry }
        let entry = try store.read(id, allowPrompt: true)
        entries[id] = entry
        return entry
    }

    func entry(_ id: UUID) throws -> AccountEntry {
        guard let entry = entries[id] else { throw VaultError.authorizationRequired }
        return entry
    }

    func save(_ entry: AccountEntry, replacing revision: UUID?) throws {
        try store.save(entry, replacing: revision)
        entries[entry.id] = entry
    }

    func delete(_ id: UUID, revision: UUID) throws {
        try store.delete(id, revision: revision)
        entries.removeValue(forKey: id)
    }
}
