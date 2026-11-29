import Foundation
import Security

/// 会话凭据存储。对应 `frontend/lib/services/auth_service.dart` 的 `AuthStateNotifier`，
/// 但把 token 放进 Keychain 而不是 `SharedPreferences`（计划任务 1 第 3 条要求）。
@MainActor
final class SessionStore: ObservableObject {
    @Published private(set) var isAuthed = false
    @Published private(set) var lastError: String?

    /// 一次性刷新去重：并发请求共享同一次刷新（任务 1 第 3 条）。
    private var refreshTask: Task<Bool, Never>?
    private var refreshAfter = Date.distantPast
    private let keychain: KeychainStore
    private let accessProvision: URL?

    /// 注入的重新登录闭包，由 `AppEnvironment` 接到 `SessionStore.relogin()`。
    var onTokenExpired: (() async -> Bool)?

    /// 登录请求用的会话；测试注入 `URLProtocol` 时替换，正式运行留空走 `.shared`。
    private let loginSession: URLSession

    init(
        loginSession: URLSession = .shared,
        keychain: KeychainStore = KeychainStore(service: AppConfig.keychainService),
        accessProvision: URL? = nil
    ) {
        self.loginSession = loginSession
        self.keychain = keychain
        self.accessProvision = accessProvision
    }

    private(set) var token: String?

    // MARK: - 生命周期

    func restore() {
        if let accessProvision,
           let password = try? String(contentsOf: accessProvision, encoding: .utf8),
           !password.isEmpty,
           keychain.write(password, account: "access-password") {
            try? FileManager.default.removeItem(at: accessProvision)
        }
        cachedPassword = keychain.read(account: "access-password")
        if let saved = keychain.read(account: "token"), !saved.isEmpty {
            adopt(token: saved)
        } else {
            token = nil
            isAuthed = false
        }
    }

    /// 用单口令换 token。成功后写入 Keychain 并把口令留在内存，供进程内续签。
    @discardableResult
    func login(password: String) async -> Bool {
        lastError = nil
        guard !password.isEmpty else {
            lastError = "请输入访问口令"
            return false
        }
        do {
            let result = try await APIClient.login(
                baseURL: AppConfig.baseUrl,
                password: password,
                urlSession: loginSession
            )
            guard let token = result, !token.isEmpty else {
                lastError = "口令不正确"
                isAuthed = false
                return false
            }
            apply(token: token, password: password)
            return true
        } catch {
            lastError = error.localizedDescription
            isAuthed = false
            return false
        }
    }

    /// token 缺失或失效时静默换取新 token。
    func relogin() async -> Bool {
        if let task = refreshTask {
            return await task.value
        }
        guard let password = cachedPassword else {
            if token != nil { clear() }
            return false
        }
        guard Date() >= refreshAfter else { return false }
        let task = Task { @MainActor [weak self] in
            guard let self else { return false }
            return await self.login(password: password)
        }
        refreshTask = task
        let ok = await task.value
        if !ok { refreshAfter = Date().addingTimeInterval(30) }
        refreshTask = nil
        return ok
    }

    func logout() {
        keychain.delete(account: "token")
        keychain.delete(account: "access-password")
        token = nil
        cachedPassword = nil
        isAuthed = false
    }

    func clear() {
        keychain.delete(account: "token")
        token = nil
        isAuthed = false
    }

    // MARK: - 内部

    private var cachedPassword: String?

    /// 采纳一份已有凭据，不写 Keychain（`restore()` 从 Keychain 读出来后走这里）。
    func adopt(token: String) {
        self.token = token
        self.isAuthed = true
    }

    private func apply(token: String, password: String) {
        cachedPassword = password
        refreshAfter = .distantPast
        keychain.write(token, account: "token")
        adopt(token: token)
    }
}

/// 极小的 Keychain 包装。只存 string，够 token 用。
struct KeychainStore {
    let service: String

    @discardableResult
    func write(_ value: String, account: String) -> Bool {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let updated = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if updated == errSecSuccess { return true }
        guard updated == errSecItemNotFound else { return false }
        var attributes = query
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess
    }

    func read(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let text = String(data: data, encoding: .utf8)
        else { return nil }
        return text
    }

    func delete(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
