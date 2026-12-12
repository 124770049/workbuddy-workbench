import Foundation
import WebKit

final class ChatBridge: NSObject, WKScriptMessageHandlerWithReply, URLSessionDataDelegate {
    private struct Request {
        let id: String
        weak var webView: WKWebView?
        var receivedBytes = 0
    }

    private var requests: [Int: Request] = [:]
    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 65
        config.timeoutIntervalForResource = 600
        return URLSession(configuration: config, delegate: self, delegateQueue: .main)
    }()

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler reply: @escaping (Any?, String?) -> Void) {
        guard message.frameInfo.isMainFrame, let webView = message.webView,
              let url = message.frameInfo.request.url, isWorkbenchURL(url),
              let body = message.body as? [String: Any], let id = body["id"] as? String,
              !id.isEmpty, id.count <= 64, let payload = body["payload"] as? [String: Any],
              requests.count < 4, let data = try? JSONSerialization.data(withJSONObject: payload),
              data.count <= 256 * 1024 else {
            reply(nil, "当前模型请求无法处理。")
            return
        }
        let configURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".workbuddy/chat.json")
        guard let file = try? Data(contentsOf: configURL), let config = try? JSONSerialization.jsonObject(with: file) as? [String: Any],
              let token = config["access_token"] as? String,
              token.range(of: #"\A[A-Za-z0-9_-]{32,128}\z"#, options: .regularExpression) != nil else {
            reply(nil, "本机模型代理尚未配置访问密钥。")
            return
        }
        var request = URLRequest(url: URL(string: "http://127.0.0.1:8090/chat")!)
        request.httpMethod = "POST"
        request.httpBody = data
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        let task = session.dataTask(with: request)
        requests[task.taskIdentifier] = Request(id: id, webView: webView)
        reply(true, nil)
        task.resume()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              response.mimeType == "text/event-stream" else {
            completionHandler(.cancel)
            return
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard var request = requests[dataTask.taskIdentifier] else { return }
        request.receivedBytes += data.count
        guard request.receivedBytes <= 2 * 1024 * 1024 else { dataTask.cancel(); return }
        requests[dataTask.taskIdentifier] = request
        send(["chunk": data.base64EncodedString()], to: request)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let request = requests.removeValue(forKey: task.taskIdentifier) else { return }
        send(["closed": true, "failed": error != nil], to: request)
    }

    private func send(_ event: [String: Any], to request: Request) {
        request.webView?.callAsyncJavaScript("window.wbChatReceive(id, event)", arguments: ["id": request.id, "event": event],
                                             in: nil, in: .page, completionHandler: nil)
    }
}
