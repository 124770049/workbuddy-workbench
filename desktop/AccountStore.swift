import Foundation
import Security

enum VaultError: LocalizedError {
    case invalidRequest, invalidAccount, invalidTOTP, invalidQR, noPassword, noTOTP
    case locked, authentication, busy, changed, keychain(OSStatus)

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
        case .busy: return "正在处理另一项账号操作。"
        case .changed: return "此账号已变更，请刷新列表后重试。"
        case .keychain(let status):
            if [errSecAuthFailed, errSecUserCanceled, errSecInteractionNotAllowed].contains(status) {
                return "macOS 未授权访问钥匙串。请重新解锁，并在系统提示时允许 Workbench 访问。"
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

    func list() throws -> [AccountEntry] {
        var match = query
        match[kSecMatchLimit as String] = kSecMatchLimitAll
        match[kSecReturnAttributes as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(match as CFDictionary, &result)
        if status == errSecItemNotFound { return [] }
        try check(status)
        guard let items = result as? [[String: Any]] else { throw VaultError.keychain(errSecDecode) }
        // macOS returns password data one item at a time, even with a service-scoped search.
        return try items.compactMap { attributes in
            guard let account = attributes[kSecAttrAccount as String] as? String,
                  let id = UUID(uuidString: account) else { throw VaultError.keychain(errSecDecode) }
            do { return try read(id) }
            catch VaultError.changed { return nil }
        }
    }

    func read(_ id: UUID) throws -> AccountEntry {
        var match = query
        match[kSecAttrAccount as String] = id.uuidString
        match[kSecMatchLimit as String] = kSecMatchLimitOne
        match[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(match as CFDictionary, &result)
        if status == errSecItemNotFound { throw VaultError.changed }
        try check(status)
        guard let data = result as? Data else { throw VaultError.keychain(errSecDecode) }
        return try JSONDecoder().decode(AccountEntry.self, from: data)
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

// The authenticated account session lives in memory and is discarded on lock.
// Only explicit edits need to write back to Keychain during the session.
final class UnlockedAccounts {
    private let store: AccountStore
    private var entries: [UUID: AccountEntry]

    init(store: AccountStore) throws {
        self.store = store
        let entries = try store.list()
        self.entries = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    var summaries: [[String: Any]] {
        entries.values
            .sorted { ($0.name + $0.username).localizedStandardCompare($1.name + $1.username) == .orderedAscending }
            .map(\.summary)
    }

    func entry(_ id: UUID) throws -> AccountEntry {
        guard let entry = entries[id] else { throw VaultError.changed }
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
