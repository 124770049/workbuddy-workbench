import AppKit
import LocalAuthentication
import UniformTypeIdentifiers
import Vision
import WebKit

private let startURL = URL(string: "tauri://localhost/")!
private let verifierURL = URL(string: "https://basetoolbox.com/zh/2fa/")!

func isWorkbenchURL(_ url: URL) -> Bool {
    url.scheme == startURL.scheme && url.host == startURL.host &&
        url.port == nil && url.user == nil && url.password == nil &&
        ["", "/", "/index.html"].contains(url.path)
}

private final class WorkbenchPage: NSObject, WKURLSchemeHandler {
    let page: Data

    init(page: Data) {
        self.page = page
    }

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        guard let url = task.request.url, isWorkbenchURL(url), task.request.httpMethod == "GET",
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: [
                "Content-Type": "text/html; charset=utf-8",
                "Cache-Control": "no-store",
                "Content-Security-Policy": "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; connect-src http://127.0.0.1:8090; img-src data:; base-uri 'none'; form-action 'none'; frame-src 'none'"
              ]) else {
            task.didFailWithError(URLError(.unsupportedURL))
            return
        }
        task.didReceive(response)
        task.didReceive(page)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}
}

private final class VaultBridge: NSObject, WKScriptMessageHandlerWithReply {
    typealias Reply = (Any?, String?) -> Void

    private enum ResultValue {
        case value(Any)
        case clipboard(text: String, expires: Date?, response: Any)
    }

    weak var app: WorkbenchApp?
    private let store = AccountStore(service: "com.pake.a132c54.accounts.v1")
    private let keychainQueue = DispatchQueue(label: "WorkBuddy.AccountKeychain")
    private var expiresAt: Date?
    private var authentication: LAContext?
    private var choosingImage = false
    private var generation = 0
    private var expiryTimer: Timer?
    // Access only on keychainQueue.
    private var unlockedAccounts: UnlockedAccounts?

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler reply: @escaping Reply) {
        guard let app, let webView = app.mainWebView, message.webView === webView,
              message.frameInfo.isMainFrame, let url = message.frameInfo.request.url, isWorkbenchURL(url),
              let request = message.body as? [String: Any], let action = request["action"] as? String else {
            reply(nil, VaultError.invalidRequest.localizedDescription)
            return
        }
        let payload = request["payload"] as? [String: Any] ?? [:]
        switch action {
        case "openVerifier":
            if NSWorkspace.shared.open(verifierURL) {
                reply(true, nil)
            } else {
                reply(nil, "无法打开默认浏览器。请复制「网页版验证器」的链接后在浏览器中打开。")
            }
        case "unlock":
            unlock(reply)
        case "lock":
            lock()
            reply(true, nil)
        default:
            do {
                try requireUnlock()
                if action == "scanQR" {
                    chooseQRCode(reply)
                } else {
                    performAsync(action, payload, reply)
                }
            } catch {
                reply(nil, safeError(error))
            }
        }
    }

    func lock() {
        generation += 1
        expiryTimer?.invalidate()
        expiryTimer = nil
        expiresAt = nil
        authentication?.invalidate()
        authentication = nil
        keychainQueue.async { self.unlockedAccounts = nil }
    }

    private func unlock(_ reply: @escaping Reply) {
        guard authentication == nil else {
            reply(nil, VaultError.busy.localizedDescription)
            return
        }
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else {
            reply(nil, VaultError.authentication.localizedDescription)
            return
        }
        authentication = context
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "解锁 WorkBuddy 的本机账号管理") { success, _ in
            DispatchQueue.main.async {
                guard self.authentication === context else {
                    reply(nil, VaultError.locked.localizedDescription)
                    return
                }
                guard success else {
                    self.authentication = nil
                    reply(nil, VaultError.authentication.localizedDescription)
                    return
                }
                self.keychainQueue.async {
                    let result = Result {
                        let accounts = UnlockedAccounts(store: self.store)
                        let summaries = try accounts.summaries()
                        self.unlockedAccounts = accounts
                        return summaries
                    }
                    DispatchQueue.main.async {
                        guard self.authentication === context else {
                            reply(nil, VaultError.locked.localizedDescription)
                            return
                        }
                        self.authentication = nil
                        do {
                            let accounts = try result.get()
                            let expiresAt = Date().addingTimeInterval(300)
                            self.expiresAt = expiresAt
                            self.expiryTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: false) { [weak self] _ in
                                self?.lock()
                            }
                            reply(["expiresAt": expiresAt.timeIntervalSince1970, "accounts": accounts], nil)
                        } catch {
                            self.lock()
                            reply(nil, self.safeError(error))
                        }
                    }
                }
            }
        }
    }

    private func requireUnlock() throws {
        guard let expiresAt, expiresAt > Date() else {
            lock()
            throw VaultError.locked
        }
    }

    private func performAsync(_ action: String, _ payload: [String: Any], _ reply: @escaping Reply) {
        let session = generation
        let deadline = expiresAt
        keychainQueue.async {
            let result = Result {
                guard let deadline, deadline > Date() else { throw VaultError.locked }
                return try self.perform(action, payload)
            }
            DispatchQueue.main.async {
                do {
                    guard session == self.generation else { throw VaultError.locked }
                    try self.requireUnlock()
                    switch try result.get() {
                    case .value(let value):
                        reply(value, nil)
                    case .clipboard(let text, let expires, let response):
                        try self.copy(text, expires: expires)
                        reply(response, nil)
                    }
                } catch {
                    reply(nil, self.safeError(error))
                }
            }
        }
    }

    private func perform(_ action: String, _ payload: [String: Any]) throws -> ResultValue {
        guard let accounts = unlockedAccounts else { throw VaultError.locked }
        switch action {
        case "list":
            return .value(try accounts.summaries())
        case "authorizeAccount":
            return .value(try accounts.authorize(try uuid("id", in: payload)).summary)
        case "save":
            return .value(try save(payload, in: accounts).summary)
        case "delete":
            try accounts.delete(try uuid("id", in: payload), revision: try uuid("revision", in: payload))
            return .value(true)
        case "copyUsername", "revealPassword", "copyPassword", "code", "copyCode":
            let entry = try accounts.entry(try uuid("id", in: payload))
            if action == "copyUsername" {
                return .clipboard(text: entry.username, expires: nil, response: true)
            }
            if action == "revealPassword" || action == "copyPassword" {
                guard let password = entry.password else { throw VaultError.noPassword }
                if action == "revealPassword" { return .value(["password": password]) }
                return .clipboard(text: password, expires: nil, response: true)
            }
            guard let totp = entry.totp else { throw VaultError.noTOTP }
            let code = try totp.code()
            let value: [String: Any] = ["code": code.value, "expiresAt": code.expiresAt]
            if action == "copyCode" {
                return .clipboard(text: code.value, expires: Date(timeIntervalSince1970: TimeInterval(code.expiresAt)), response: value)
            }
            return .value(value)
        default:
            throw VaultError.invalidRequest
        }
    }

    private func save(_ payload: [String: Any], in accounts: UnlockedAccounts) throws -> AccountEntry {
        let name = (payload["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let username = (payload["username"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let password = payload["password"] as? String ?? ""
        let setup = (payload["totpSetup"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !username.isEmpty, name.count <= 160, username.count <= 320,
              password.utf8.count <= 4096 else { throw VaultError.invalidAccount }
        var previous: AccountEntry?
        if payload["id"] != nil {
            let existing = try accounts.entry(try uuid("id", in: payload))
            guard existing.revision == (try uuid("revision", in: payload)) else { throw VaultError.changed }
            previous = existing
        }
        var newPassword = previous?.password
        if payload["removePassword"] as? Bool == true { newPassword = nil }
        if !password.isEmpty { newPassword = password }
        var totp = previous?.totp
        if payload["removeTOTP"] as? Bool == true { totp = nil }
        if !setup.isEmpty { totp = try TOTP(setup: setup) }
        let entry = AccountEntry(id: previous?.id ?? UUID(), revision: UUID(), name: name, username: username,
                                 password: newPassword, totp: totp, status: try accountStatus(payload["status"], previous?.status))
        try accounts.save(entry, replacing: previous?.revision)
        return entry
    }

    private func accountStatus(_ value: Any?, _ previous: String?) throws -> String? {
        guard let value else { return previous }
        guard let text = value as? String else { throw VaultError.invalidAccount }
        let status = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard status.count <= 80 else { throw VaultError.invalidAccount }
        return status.isEmpty ? nil : status
    }

    private func uuid(_ key: String, in payload: [String: Any]) throws -> UUID {
        guard let text = payload[key] as? String, let id = UUID(uuidString: text) else { throw VaultError.invalidRequest }
        return id
    }

    private func copy(_ text: String, expires: Date? = nil) throws {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        guard pasteboard.setString(text, forType: .string) else { throw VaultError.invalidRequest }
        let change = pasteboard.changeCount
        let seconds = min(45, max(0.1, expires?.timeIntervalSinceNow ?? 45))
        Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { _ in
            if NSPasteboard.general.changeCount == change {
                NSPasteboard.general.clearContents()
            }
        }
    }

    private func chooseQRCode(_ reply: @escaping Reply) {
        guard let window = app?.mainWindow, !choosingImage else {
            reply(nil, VaultError.busy.localizedDescription)
            return
        }
        choosingImage = true
        let session = generation
        let panel = NSOpenPanel()
        panel.message = "选择保存了 2FA 设置二维码的图片"
        panel.allowedContentTypes = [.image]
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else {
                self.choosingImage = false
                reply(NSNull(), nil)
                return
            }
            DispatchQueue.global(qos: .userInitiated).async {
                let result = Result { try Self.decodeQR(url) }
                DispatchQueue.main.async {
                    self.choosingImage = false
                    do {
                        guard session == self.generation else { throw VaultError.locked }
                        try self.requireUnlock()
                        reply(try result.get(), nil)
                    } catch {
                        reply(nil, self.safeError(error))
                    }
                }
            }
        }
    }

    private static func decodeQR(_ file: URL) throws -> String {
        guard let bytes = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, bytes <= 16_777_216 else {
            throw VaultError.invalidQR
        }
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        try VNImageRequestHandler(url: file).perform([request])
        let codes = (request.results ?? []).compactMap(\.payloadStringValue).filter {
            $0.lowercased().hasPrefix("otpauth://totp/") && (try? TOTP(setup: $0)) != nil
        }
        guard codes.count == 1, let code = codes.first else { throw VaultError.invalidQR }
        return code
    }

    private func safeError(_ error: Error) -> String {
        (error as? VaultError)?.localizedDescription ?? "账号操作未完成，请重试。"
    }
}

private final class WorkspaceClipboard: NSObject, WKScriptMessageHandlerWithReply {
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler reply: @escaping (Any?, String?) -> Void) {
        guard message.frameInfo.isMainFrame, let url = message.frameInfo.request.url, isWorkbenchURL(url),
              let text = message.body as? String else {
            reply(nil, "复制请求无效。")
            return
        }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if pasteboard.setString(text, forType: .string) { reply(true, nil) }
        else { reply(nil, "复制失败。") }
    }
}

@main
private final class WorkbenchApp: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKUIDelegate, NSWindowDelegate {
    private let vault = VaultBridge()
    private let chat = ChatBridge()
    fileprivate var mainWindow: NSWindow?
    fileprivate var mainWebView: WKWebView?

    static func main() {
        let app = NSApplication.shared
        let delegate = WorkbenchApp()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        makeMenu()
        guard let url = Bundle.main.url(forResource: "index", withExtension: "html"),
              let page = try? Data(contentsOf: url) else {
            let alert = NSAlert()
            alert.messageText = "无法读取工作台页面"
            alert.informativeText = "请重新打包 Workbench.app。"
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        // Keep the previous app's origin alongside its bundle identifier so existing WebKit storage stays addressable.
        configuration.setURLSchemeHandler(WorkbenchPage(page: page), forURLScheme: startURL.scheme!)
        configuration.userContentController.addScriptMessageHandler(vault, contentWorld: .page, name: "workbenchVault")
        configuration.userContentController.addScriptMessageHandler(chat, contentWorld: .page, name: "workbenchChat")
        configuration.userContentController.addScriptMessageHandler(WorkspaceClipboard(), contentWorld: .page,
                                                                    name: "workbenchClipboard")
        vault.app = self
        let webView = WKWebView(frame: .zero, configuration: configuration)
        let window = makeWindow(title: "Workbench", size: NSSize(width: 1280, height: 860), webView: webView)
        mainWebView = webView
        mainWindow = window
        window.minSize = NSSize(width: 740, height: 540)
        webView.load(URLRequest(url: startURL, cachePolicy: .reloadIgnoringLocalCacheData))
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func makeWindow(title: String, size: NSSize, webView: WKWebView) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = title
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.contentView = webView
        webView.navigationDelegate = self
        webView.uiDelegate = self
        window.center()
        return window
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === mainWindow else { return }
        vault.lock()
        mainWindow = nil
        mainWebView = nil
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { decisionHandler(.cancel); return }
        if webView === mainWebView, isWorkbenchURL(url), action.targetFrame?.isMainFrame == true {
            decisionHandler(.allow)
            return
        }
        if action.navigationType == .linkActivated { openExternal(url) }
        decisionHandler(.cancel)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if action.navigationType == .linkActivated, let url = action.request.url { openExternal(url) }
        return nil
    }

    private func openExternal(_ url: URL) {
        if ["https", "http"].contains(url.scheme ?? ""), url.user == nil, url.password == nil {
            NSWorkspace.shared.open(url)
        }
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        guard let window = webView.window else { completionHandler(nil); return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.beginSheetModal(for: window) { response in
            completionHandler(response == .OK ? panel.urls : nil)
        }
    }

    private func makeMenu() {
        let bar = NSMenu()
        let workbench = NSMenuItem()
        let appMenu = NSMenu(title: "Workbench")
        appMenu.addItem(withTitle: "退出 Workbench", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        workbench.submenu = appMenu
        bar.addItem(workbench)
        let edit = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        for (title, action, key) in [
            ("撤销", "undo:", "z"), ("剪切", "cut:", "x"), ("复制", "copy:", "c"),
            ("粘贴", "paste:", "v"), ("全选", "selectAll:", "a")
        ] {
            editMenu.addItem(withTitle: title, action: Selector(action), keyEquivalent: key)
        }
        edit.submenu = editMenu
        bar.addItem(edit)
        NSApp.mainMenu = bar
    }
}
