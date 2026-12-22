// QwenBridgeServer.swift
// Loopback TLS server and local request routing.

import Darwin
import Foundation
import Network
import Security

// MARK: - HTTP/1.1 Request & Response Primitives

struct QwenHTTPRequest {
    let method: String
    let path: String
    let headers: [String: String] // lowercased keys
    let body: Data

    var host: String {
        let raw = headers["host"] ?? ""
        if raw.hasPrefix("["), let end = raw.firstIndex(of: "]") {
            return String(raw[raw.index(after: raw.startIndex)..<end]).lowercased()
        }
        return (raw.split(separator: ":", maxSplits: 1).first.map(String.init) ?? raw)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }
}

struct QwenHTTPResponse {
    let statusCode: Int
    let reason: String
    let headers: [(String, String)]
    let body: Data

    func serialize() -> Data {
        var out = "HTTP/1.1 \(statusCode) \(reason)\r\n"
        var hasContentLength = false
        var hasConnection = false
        for (k, v) in headers {
            if k.lowercased() == "content-length" { hasContentLength = true }
            if k.lowercased() == "connection" { hasConnection = true }
            out += "\(k): \(v)\r\n"
        }
        if !hasContentLength {
            out += "Content-Length: \(body.count)\r\n"
        }
        if !hasConnection {
            out += "Connection: close\r\n"
        }
        out += "\r\n"
        var data = Data(out.utf8)
        data.append(body)
        return data
    }

    static func sse(_ sseText: String) -> QwenHTTPResponse {
        QwenHTTPResponse(
            statusCode: 200,
            reason: "OK",
            headers: [
                ("Content-Type", "text/event-stream; charset=utf-8"),
                ("Cache-Control", "no-cache"),
            ],
            body: Data(sseText.utf8)
        )
    }

    static func json(_ object: Any, statusCode: Int = 200, reason: String = "OK") -> QwenHTTPResponse {
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.withoutEscapingSlashes])) ?? Data("{}".utf8)
        return QwenHTTPResponse(
            statusCode: statusCode,
            reason: reason,
            headers: [("Content-Type", "application/json; charset=utf-8")],
            body: data
        )
    }

    static func plain(_ text: String, statusCode: Int, reason: String) -> QwenHTTPResponse {
        QwenHTTPResponse(
            statusCode: statusCode,
            reason: reason,
            headers: [("Content-Type", "text/plain; charset=utf-8")],
            body: Data(text.utf8)
        )
    }

    static func html(_ htmlText: String, statusCode: Int = 200, reason: String = "OK", extraHeaders: [(String, String)] = []) -> QwenHTTPResponse {
        var hdrs: [(String, String)] = [
            ("Content-Type", "text/html; charset=utf-8"),
            ("Cache-Control", "no-store"),
            ("Content-Security-Policy", "default-src 'none'; style-src 'unsafe-inline'"),
        ]
        hdrs.append(contentsOf: extraHeaders)
        return QwenHTTPResponse(statusCode: statusCode, reason: reason, headers: hdrs, body: Data(htmlText.utf8))
    }

    static func redirect(_ location: String, extraHeaders: [(String, String)] = []) -> QwenHTTPResponse {
        let safeLocation = location.replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: "")
        var hdrs: [(String, String)] = [
            ("Location", safeLocation),
            ("Cache-Control", "no-store"),
        ]
        hdrs.append(contentsOf: extraHeaders)
        return QwenHTTPResponse(statusCode: 302, reason: "Found", headers: hdrs, body: Data())
    }
}

enum QwenHTTPParser {
    static let maxHeaderBytes = 64 * 1024
    static let maxBodyBytes = 16 * 1024 * 1024

    enum ParseState {
        case incomplete
        case complete(QwenHTTPRequest)
        case invalid(String)
    }

    static func tryParse(_ buffer: Data) -> ParseState {
        let sep = Data("\r\n\r\n".utf8)
        guard let headerEnd = buffer.range(of: sep) else {
            return buffer.count > maxHeaderBytes ? .invalid("Header too large") : .incomplete
        }
        let headerData = buffer[..<headerEnd.lowerBound]
        guard let headerStr = String(data: headerData, encoding: .utf8) else {
            return .invalid("Non-UTF8 HTTP header")
        }
        let lines = headerStr.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return .invalid("Empty request line") }
        let parts = requestLine.split(separator: " ", maxSplits: 2)
        guard parts.count >= 2 else { return .invalid("Malformed request line") }
        let method = String(parts[0])
        let path = String(parts[1])

        var headers: [String: String] = [:]
        for line in lines.dropFirst() where !line.isEmpty {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
            let value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            let key = name.lowercased()
            if ["host", "user-agent", "content-length", "transfer-encoding"].contains(key), headers[key] != nil {
                return .invalid("Ambiguous request")
            }
            headers[key] = value
        }

        let bodySlice = buffer[headerEnd.upperBound...]
        let availableBodyBytes = bodySlice.count
        if let te = headers["transfer-encoding"]?.lowercased() {
            guard te == "chunked", headers["content-length"] == nil else { return .invalid("Ambiguous encoding") }
            switch decodeChunkedBody(Data(bodySlice)) {
            case .incomplete:
                return availableBodyBytes > maxBodyBytes ? .invalid("Chunked body too large") : .incomplete
            case .invalid(let msg):
                return .invalid(msg)
            case .complete(let decoded):
                return .complete(QwenHTTPRequest(method: method, path: path, headers: headers, body: decoded))
            }
        }

        let contentLength: Int
        if let clRaw = headers["content-length"] {
            let trimmedCL = clRaw.trimmingCharacters(in: .whitespaces)
            guard !trimmedCL.isEmpty, trimmedCL.allSatisfy({ $0.isASCII && $0.isNumber }), let parsedCL = Int(trimmedCL) else {
                return .invalid("Invalid Content-Length")
            }
            contentLength = parsedCL
        } else {
            contentLength = 0
        }
        if contentLength < 0 || contentLength > maxBodyBytes {
            return .invalid("Invalid Content-Length")
        }
        if availableBodyBytes < contentLength {
            return .incomplete
        }
        let body = Data(bodySlice.prefix(contentLength))
        return .complete(QwenHTTPRequest(method: method, path: path, headers: headers, body: body))
    }

    private enum ChunkState {
        case incomplete
        case complete(Data)
        case invalid(String)
    }

    private static func decodeChunkedBody(_ data: Data) -> ChunkState {
        var out = Data()
        var cursor = data.startIndex
        let crlf = Data("\r\n".utf8)
        while true {
            guard let lineEnd = data.range(of: crlf, in: cursor..<data.endIndex) else { return .incomplete }
            guard let sizeLine = String(data: data[cursor..<lineEnd.lowerBound], encoding: .utf8) else { return .invalid("Bad chunk size") }
            let hexPart = sizeLine.split(separator: ";", maxSplits: 1).first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
            guard let chunkLen = Int(hexPart, radix: 16), chunkLen >= 0 else { return .invalid("Non-hex chunk size") }
            cursor = lineEnd.upperBound
            if chunkLen == 0 {
                // Ensure trailing CRLF (or trailers + CRLF) arrived.
                if cursor + 2 <= data.endIndex {
                    guard data[cursor...].starts(with: crlf) else { return .invalid("Bad chunk terminator") }
                    return .complete(out)
                }
                return .incomplete
            }
            if chunkLen > maxBodyBytes - out.count { return .invalid("Decoded chunked body too large") }
            guard cursor + chunkLen + 2 <= data.endIndex else { return .incomplete }
            guard data[(cursor + chunkLen)...].starts(with: crlf) else { return .invalid("Bad chunk terminator") }
            out.append(data[cursor..<(cursor + chunkLen)])
            cursor += chunkLen + 2
        }
    }
}

// MARK: - Local account requests

final class QwenLocalOAuthStore {
    private let lock = NSLock()
    private var issuedCodes: [String: TimeInterval] = [:]
    private let ttlSeconds: TimeInterval = 600
    private let maxEntries = 64

    func issueCode(now: TimeInterval = Date().timeIntervalSince1970) -> String {
        let code = QwenBridgeConstants.oauthLocalCodePrefix + QwenLocalOAuth.randomHex(byteCount: 16)
        lock.lock()
        pruneLocked(now: now)
        if issuedCodes.count >= maxEntries, let oldest = issuedCodes.min(by: { $0.value < $1.value })?.key {
            issuedCodes.removeValue(forKey: oldest)
        }
        issuedCodes[code] = now + ttlSeconds
        lock.unlock()
        return code
    }

    func consumeCode(_ code: String, now: TimeInterval = Date().timeIntervalSince1970) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        pruneLocked(now: now)
        guard let exp = issuedCodes.removeValue(forKey: code) else { return false }
        return exp >= now
    }

    private func pruneLocked(now: TimeInterval) {
        issuedCodes = issuedCodes.filter { $0.value >= now }
    }
}

enum QwenLocalOAuth {
    private static let queryAllowed: CharacterSet = {
        CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
    }()

    static func randomHex(byteCount: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: max(1, byteCount))
        if SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess {
            return bytes.map { String(format: "%02x", $0) }.joined()
        }
        return (UUID().uuidString + UUID().uuidString).replacingOccurrences(of: "-", with: "").lowercased().prefix(byteCount * 2).description
    }

    static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func makeJWT(payload: [String: Any]) -> String {
        let headerData = (try? JSONSerialization.data(withJSONObject: ["alg": "HS256", "typ": "JWT"], options: [.sortedKeys])) ?? Data(#"{"alg":"HS256","typ":"JWT"}"#.utf8)
        let payloadData = (try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data("{}".utf8)
        var sigBytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, sigBytes.count, &sigBytes)
        return "\(base64URLEncode(headerData)).\(base64URLEncode(payloadData)).\(base64URLEncode(Data(sigBytes)))"
    }

    static func makeTokenResponse(label: String, clientID: String? = nil, now: TimeInterval = Date().timeIntervalSince1970) -> [String: Any] {
        let iat = Int(now)
        let ttl = 2_592_000 // 30 days (auto-refreshes locally forever)
        let exp = iat + ttl
        let audience = (clientID?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? "yabuli-xf32fdm9485"
        let accessToken = makeJWT(payload: [
            "sub": QwenBridgeConstants.oauthLocalAccountID,
            "iss": QwenBridgeConstants.oauthLocalAccountID,
            "iat": iat,
            "exp": exp,
        ])
        let idToken = makeJWT(payload: [
            "sub": QwenBridgeConstants.oauthLocalAccountID,
            "iss": "https://\(QwenBridgeConstants.oauthHost)/gateway",
            "aud": audience,
            "name": label,
            "iat": iat,
            "exp": exp,
        ])
        let refreshToken = QwenBridgeConstants.oauthLocalRefreshPrefix + randomHex(byteCount: 16)
        return [
            "access_token": accessToken,
            "refresh_token": refreshToken,
            "id_token": idToken,
            "scope": "profile openid",
            "expires_in": ttl,
            "token_type": "Bearer",
        ]
    }

    static func isLocalToken(_ rawTokenOrHeader: String?) -> Bool {
        guard let raw = rawTokenOrHeader?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return false
        }
        let token = raw.split(separator: " ").last.map(String.init) ?? raw
        if token.hasPrefix(QwenBridgeConstants.oauthLocalRefreshPrefix)
            && token.count >= QwenBridgeConstants.oauthLocalRefreshPrefix.count + 16 {
            return true
        }
        let segments = token.split(separator: ".")
        guard segments.count >= 2 else { return false }
        var b64 = String(segments[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let rem = b64.count % 4
        if rem != 0 { b64 += String(repeating: "=", count: 4 - rem) }
        guard let data = Data(base64Encoded: b64),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return false
        }
        let iss = (json["iss"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let sub = (json["sub"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return iss == QwenBridgeConstants.oauthLocalAccountID || sub == QwenBridgeConstants.oauthLocalAccountID
    }

    static func encodeQueryValue(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: queryAllowed) ?? ""
    }

    static func parseQueryString(_ raw: String) -> [String: String] {
        var out: [String: String] = [:]
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return out }
        for pair in trimmed.split(separator: "&", omittingEmptySubsequences: true) {
            let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let rawKey = String(parts[0]).replacingOccurrences(of: "+", with: " ")
            let rawVal = parts.count > 1 ? String(parts[1]).replacingOccurrences(of: "+", with: " ") : ""
            let key = rawKey.removingPercentEncoding ?? rawKey
            let val = rawVal.removingPercentEncoding ?? rawVal
            if !key.isEmpty { out[key] = val }
        }
        return out
    }

    static func parseFormOrJSON(_ body: Data) -> [String: String] {
        if let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any] {
            var out: [String: String] = [:]
            for (k, v) in json {
                if let s = v as? String { out[k] = s }
            }
            if !out.isEmpty { return out }
        }
        let str = String(decoding: body, as: UTF8.self)
        return parseQueryString(str)
    }

    static func htmlEscape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }

    static func renderChooserHTML(
        modelLabel: String,
        state: String?,
        redirectURI: String,
        acceptLanguage: String?
    ) -> String {
        let lang = (acceptLanguage ?? "").lowercased()
        let isZh = lang.hasPrefix("zh") || lang.contains("zh-")
        let isJa = !isZh && (lang.hasPrefix("ja") || lang.contains("ja-"))

        let title: String
        let subtitle: String
        let primaryBtn: String
        let primaryHint: String
        let footerNote: String

        if isZh {
            title = "千问桥接本地授权"
            subtitle = "Mac解锁助手（MacOverseas）本地桥接正在运行，Siri 实际会转发到你配置的自定义模型。"
            primaryBtn = "免手机号 · 一键本地快捷授权（推荐）"
            primaryHint = "无需注册千问、无需中国大陆 +86 手机号，纯本机完成授权。"
            footerNote = "随时可在系统设置退出登录，或在 Mac解锁助手「安全回退」一键清理。"
        } else if isJa {
            title = "Qwen ブリッジのローカル認証"
            subtitle = "MacOverseas ローカルブリッジ稼働中。Siri の質問は設定したカスタムモデルへ転送されます。"
            primaryBtn = "電話番号不要・ワンクリックローカル認証（推奨）"
            primaryHint = "中国の +86 電話番号や Qwen アカウント不要で即座に認証完了（ローカル完結）。"
            footerNote = "システム設定からいつでもサインアウトできます。"
        } else {
            title = "Local Sign-In for Siri Bridge"
            subtitle = "MacOverseas local bridge is active — Siri requests will route directly to your custom model."
            primaryBtn = "Instant Local Sign-In (No +86 Phone Needed)"
            primaryHint = "No Qwen account or China phone number required. Completes locally."
            footerNote = "You can sign out in System Settings anytime, or remove via Restore in MacOverseas."
        }

        var localParams = "redirect_uri=\(encodeQueryValue(redirectURI))"
        if let state, !state.isEmpty {
            localParams += "&state=\(encodeQueryValue(state))"
        }
        let localHref = "\(QwenBridgeConstants.oauthLocalCompletePath)?\(localParams)"
        let escModel = htmlEscape(modelLabel)
        return """
        <!doctype html>
        <html lang="\(isZh ? "zh-CN" : (isJa ? "ja" : "en"))">
        <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width,initial-scale=1" />
        <title>\(htmlEscape(title)) · MacOverseas</title>
        <style>
          :root { color-scheme: light dark; --bg: #f5f5f7; --card: #ffffff; --text: #1d1d1f; --sub: #6e6e73; --border: rgba(0,0,0,0.09); --accent: #0071e3; --accent-hover: #0077ed; --sec-bg: rgba(0,0,0,0.045); --sec-hover: rgba(0,0,0,0.08); }
          @media (prefers-color-scheme: dark) {
            :root { --bg: #161618; --card: #222226; --text: #f5f5f7; --sub: #a1a1a6; --border: rgba(255,255,255,0.12); --accent: #0a84ff; --accent-hover: #2997ff; --sec-bg: rgba(255,255,255,0.08); --sec-hover: rgba(255,255,255,0.13); }
          }
          * { box-sizing: border-box; }
          body { margin: 0; min-height: 100vh; display: flex; align-items: center; justify-content: center; padding: 24px 16px; background: var(--bg); color: var(--text); font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Helvetica Neue", sans-serif; -webkit-font-smoothing: antialiased; }
          .card { width: 100%; max-width: 432px; background: var(--card); border: 1px solid var(--border); border-radius: 18px; padding: 26px 24px 22px; box-shadow: 0 12px 32px rgba(0,0,0,0.08); }
          .pill { display: inline-flex; align-items: center; gap: 6px; padding: 4px 10px; border-radius: 999px; font-size: 12px; font-weight: 600; background: var(--sec-bg); color: var(--text); margin-bottom: 14px; }
          .dot { width: 7px; height: 7px; border-radius: 50%; background: #30d158; }
          h1 { margin: 0 0 8px; font-size: 19px; font-weight: 700; line-height: 1.3; }
          .sub { margin: 0 0 20px; font-size: 13px; line-height: 1.5; color: var(--sub); }
          .btn { display: block; width: 100%; text-align: center; text-decoration: none; border-radius: 11px; padding: 12px 14px; font-size: 14px; font-weight: 600; transition: background 0.15s ease; }
          .btn.primary { background: var(--accent); color: #ffffff; }
          .btn.primary:hover { background: var(--accent-hover); }
          .hint { margin: 7px 2px 0; font-size: 12px; line-height: 1.45; color: var(--sub); }
          .foot { margin-top: 18px; padding-top: 14px; border-top: 1px solid var(--border); font-size: 11.5px; line-height: 1.45; color: var(--sub); text-align: center; }
        </style>
        </head>
        <body>
          <main class="card">
            <div class="pill"><span class="dot"></span>MacOverseas · \(escModel)</div>
            <h1>\(htmlEscape(title))</h1>
            <p class="sub">\(htmlEscape(subtitle))</p>
            <a class="btn primary" href="\(htmlEscape(localHref))">\(htmlEscape(primaryBtn))</a>
            <p class="hint">\(htmlEscape(primaryHint))</p>
            <p class="foot">\(htmlEscape(footerNote))</p>
          </main>
        </body>
        </html>
        """
    }
}

// MARK: - Qwen Bridge Request Orchestrator (Injectable for Deterministic Unit Tests)

final class QwenBridgeOrchestrator {
    typealias ChatExecutor = (QwenBridgeConfig, String, [QwenMessage], Bool, Bool) throws -> QwenLLMReply
    typealias StreamingChatExecutor = (QwenBridgeConfig, String, [QwenMessage], Bool, Bool, @escaping (String) -> Void) throws -> QwenLLMReply
    typealias ImageExecutor = (QwenBridgeConfig, String, [(mime: String, base64: String)]) throws -> Data

    private let config: QwenBridgeConfig
    let sessions: QwenSessionStore
    let images: QwenImageStore
    let localOAuth: QwenLocalOAuthStore
    private let chatExecutor: ChatExecutor
    private let streamingChatExecutor: StreamingChatExecutor?
    private let usesDefaultStreamingExec: Bool
    private let imageExecutor: ImageExecutor

    init(
        config: QwenBridgeConfig,
        sessions: QwenSessionStore = QwenSessionStore(),
        images: QwenImageStore = QwenImageStore(),
        localOAuth: QwenLocalOAuthStore = QwenLocalOAuthStore(),
        chatExecutor: ChatExecutor? = nil,
        streamingChatExecutor: StreamingChatExecutor? = nil,
        imageExecutor: @escaping ImageExecutor = { cfg, prompt, refs in
            try QwenBridgeLLMClient.generateImageBytes(config: cfg, prompt: prompt, referenceImages: refs)
        }
    ) {
        self.config = config
        self.sessions = sessions
        self.images = images
        self.localOAuth = localOAuth
        let usesDefaultChat = (chatExecutor == nil)
        self.chatExecutor = chatExecutor ?? { cfg, sys, msgs, imgTool, webSearch in
            try QwenBridgeLLMClient.callChat(config: cfg, systemPrompt: sys, messages: msgs, allowImageTool: imgTool, allowWebSearch: webSearch)
        }
        if let streamingChatExecutor {
            self.streamingChatExecutor = streamingChatExecutor
            self.usesDefaultStreamingExec = false
        } else if usesDefaultChat {
            self.streamingChatExecutor = { cfg, sys, msgs, imgTool, webSearch, onDelta in
                try QwenBridgeLLMClient.callChatStreaming(
                    config: cfg,
                    systemPrompt: sys,
                    messages: msgs,
                    allowImageTool: imgTool,
                    allowWebSearch: webSearch,
                    onTextDelta: onDelta
                )
            }
            self.usesDefaultStreamingExec = true
        } else {
            // Custom non-streaming chatExecutor injected in unit tests -> keep deterministic batch path
            self.streamingChatExecutor = nil
            self.usesDefaultStreamingExec = false
        }
        self.imageExecutor = imageExecutor
    }

    /// Blocks browser `no-cors` / cross-origin CSRF POST requests against localhost:443 API endpoints.
    static func isForbiddenBrowserOriginRequest(_ req: QwenHTTPRequest, requireJSON: Bool) -> Bool {
        if let origin = req.headers["origin"]?.trimmingCharacters(in: .whitespacesAndNewlines), !origin.isEmpty {
            return true
        }
        if let secFetch = req.headers["sec-fetch-site"]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           !secFetch.isEmpty, secFetch != "none" {
            return true
        }
        if requireJSON, let rawCT = req.headers["content-type"]?.trimmingCharacters(in: .whitespacesAndNewlines), !rawCT.isEmpty {
            let ct = rawCT.lowercased()
            if !ct.contains("application/json") {
                return true
            }
        }
        return false
    }

    /// Deduplicates overlapping history if macOS sends full multi-turn `input[]` alongside session memory.
    static func mergeSessionMessages(prior: [QwenMessage], incoming: [QwenMessage]) -> [QwenMessage] {
        guard !prior.isEmpty else { return incoming }
        guard !incoming.isEmpty else { return prior }
        let maxOverlap = min(prior.count, incoming.count)
        for overlap in stride(from: maxOverlap, through: 1, by: -1) {
            if Array(prior.suffix(overlap)) == Array(incoming.prefix(overlap)) {
                return prior + Array(incoming.dropFirst(overlap))
            }
        }
        return prior + incoming
    }

    func handle(_ req: QwenHTTPRequest) -> Data {
        var result = Data()
        route(req, stream: nil, cancellation: nil) { result.append($0) }
        return result
    }

    func handleStreaming(_ req: QwenHTTPRequest, cancellation: QwenStreamCancellation? = nil, writeChunk: @escaping (Data) -> Void) {
        route(req, stream: streamingChatExecutor, cancellation: cancellation, writeChunk: writeChunk)
    }

    private func route(_ req: QwenHTTPRequest, stream: StreamingChatExecutor?, cancellation: QwenStreamCancellation?, writeChunk: @escaping (Data) -> Void) {
        let cfg = config
        let host = req.host
        let method = req.method.uppercased()
        func reject(_ message: String) {
            writeChunk(QwenHTTPResponse.plain("本机已拒绝：" + message, statusCode: 403, reason: "Forbidden").serialize())
        }

        // 1. Local generated image hosting (`yabuli-sh-prod.oss-cn-shanghai.aliyuncs.com/.../siri-llm/<id>.<ext>`)
        if host == QwenBridgeConstants.imageHost && method == "GET",
           let imageID = QwenImageStore.extractImageID(fromPath: req.path) {
            guard let stored = images.lookup(id: imageID) else {
                return reject("图片不存在或已过期。")
            }
            return writeChunk(QwenHTTPResponse(
                statusCode: 200,
                reason: "OK",
                headers: [
                    ("Content-Type", stored.mime),
                    ("Cache-Control", "no-store"),
                ],
                body: stored.data
            ).serialize())
        }

        if host == QwenBridgeConstants.oauthHost, let reply = handleOAuthRequest(req, method: method, config: cfg) {
            return writeChunk(reply)
        }
        guard host == QwenBridgeConstants.siriHost, method == "POST",
              !Self.isForbiddenBrowserOriginRequest(req, requireJSON: true),
              QwenProtocol.isResponsesEndpoint(path: req.path),
              let parsed = QwenProtocol.parseRequest(path: req.path, userAgent: req.headers["user-agent"], bodyData: req.body) else {
            return reject("无法识别此请求或附件。")
        }
        switch parsed.feature {
        case .chat where !cfg.enableChat, .compose where !cfg.enableCompose, .vision where !cfg.enableVision:
            return reject("该功能已关闭。")
        default: break
        }
        if !cfg.enableVision && parsed.messages.contains(where: { message in
            message.parts.contains { if case .image = $0 { return true }; return false }
        }) {
            return reject("图片识别已关闭。")
        }
        guard cfg.canSendChat else { return reject("请检查服务商地址、模型和 API Key。") }
        if let stream, parsed.feature != .compose {
            streamAIRequest(parsed, config: cfg, streamExec: stream, cancellation: cancellation, writeChunk: writeChunk)
        } else {
            writeChunk(handleAIRequest(parsed, config: cfg).serialize())
        }
    }

    private func handleOAuthRequest(_ req: QwenHTTPRequest, method: String, config cfg: QwenBridgeConfig) -> Data? {
        let splitPath = req.path.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        let cleanPath = splitPath.first.map(String.init) ?? req.path
        let rawQuery = splitPath.count > 1 ? String(splitPath[1]) : ""
        let modelLabel = cfg.effectiveModel.isEmpty
            ? cfg.provider.shortLabel
            : "\(cfg.provider.shortLabel) · \(cfg.effectiveModel)"

        // (a) Account display name (`/gateway/oauth2/me`) — always serve locally for local tokens even if label override is off
        if method == "GET" && cleanPath == QwenBridgeConstants.accountPath {
            let auth = req.headers["authorization"]
            let isLocal = QwenLocalOAuth.isLocalToken(auth)
            if cfg.enableAccountLabel || isLocal {
                let extracted = QwenProtocol.extractAccountID(fromAuthorizationHeader: auth)
                let id = (extracted == "0" && isLocal) ? QwenBridgeConstants.oauthLocalAccountID : extracted
                return QwenHTTPResponse.json(["id": id, "name": modelLabel]).serialize()
            }
            return nil
        }

        if method == "GET" && cleanPath == QwenBridgeConstants.oauthAuthorizePath {
            let query = QwenLocalOAuth.parseQueryString(rawQuery)
            guard let redirectURI = query["redirect_uri"], redirectURI == QwenBridgeConstants.oauthAllowedRedirectURI else {
                return nil
            }
            let html = QwenLocalOAuth.renderChooserHTML(
                modelLabel: modelLabel,
                state: query["state"],
                redirectURI: redirectURI,
                acceptLanguage: req.headers["accept-language"]
            )
            return QwenHTTPResponse.html(html).serialize()
        }

        // (c) Instant no-phone local sign-in completion -> 302 to Apple's custom scheme callback
        if method == "GET" && cleanPath == QwenBridgeConstants.oauthLocalCompletePath {
            let query = QwenLocalOAuth.parseQueryString(rawQuery)
            guard let redirectURI = query["redirect_uri"], redirectURI == QwenBridgeConstants.oauthAllowedRedirectURI else {
                return QwenHTTPResponse.plain("Invalid redirect_uri", statusCode: 400, reason: "Bad Request").serialize()
            }
            let code = localOAuth.issueCode()
            var callback = "\(redirectURI)?code=\(QwenLocalOAuth.encodeQueryValue(code))"
            if let state = query["state"], !state.isEmpty {
                callback += "&state=\(QwenLocalOAuth.encodeQueryValue(state))"
            }
            return QwenHTTPResponse.redirect(callback).serialize()
        }

        // (e) Local OAuth token exchange & infinite local refresh (`/gateway/oauth2/token`)
        if method == "POST" && cleanPath == QwenBridgeConstants.oauthTokenPath {
            if Self.isForbiddenBrowserOriginRequest(req, requireJSON: false) {
                return QwenHTTPResponse.plain("Forbidden cross-origin token request", statusCode: 403, reason: "Forbidden").serialize()
            }
            let params = QwenLocalOAuth.parseFormOrJSON(req.body)
            let grantType = params["grant_type"] ?? ""
            let clientID = params["client_id"]
            if grantType == "authorization_code",
               let code = params["code"],
               code.hasPrefix(QwenBridgeConstants.oauthLocalCodePrefix) {
                guard localOAuth.consumeCode(code) else {
                    return QwenHTTPResponse.json(
                        ["error": "invalid_grant", "error_description": "Local authorization code expired or already used"],
                        statusCode: 400,
                        reason: "Bad Request"
                    ).serialize()
                }
                return QwenHTTPResponse.json(QwenLocalOAuth.makeTokenResponse(label: modelLabel, clientID: clientID)).serialize()
            }
            if grantType == "refresh_token",
               let rt = params["refresh_token"],
               QwenLocalOAuth.isLocalToken(rt) {
                return QwenHTTPResponse.json(QwenLocalOAuth.makeTokenResponse(label: modelLabel, clientID: clientID)).serialize()
            }
            return nil
        }

        // (f) Local OAuth sign-out revoke (`/gateway/oauth2/revoke`)
        if method == "POST" && cleanPath == QwenBridgeConstants.oauthRevokePath {
            if Self.isForbiddenBrowserOriginRequest(req, requireJSON: false) {
                return QwenHTTPResponse.plain("Forbidden cross-origin revoke request", statusCode: 403, reason: "Forbidden").serialize()
            }
            let params = QwenLocalOAuth.parseFormOrJSON(req.body)
            if let token = params["token"], QwenLocalOAuth.isLocalToken(token) {
                let hint = params["token_type_hint"]
                    ?? (token.hasPrefix(QwenBridgeConstants.oauthLocalRefreshPrefix) ? "refresh_token" : "access_token")
                return QwenHTTPResponse.json([
                    "token_type_hint": hint,
                    "token": token,
                    "message": "ok",
                ]).serialize()
            }
            return nil
        }

        return nil
    }

    private func streamAIRequest(_ parsed: QwenParsedRequest, config cfg: QwenBridgeConfig,
                                 streamExec: StreamingChatExecutor, cancellation: QwenStreamCancellation?, writeChunk: @escaping (Data) -> Void) {
        let resumed = parsed.sessionID != nil
        let sessionID = parsed.sessionID ?? QwenProtocol.newSessionID()
        let prior = parsed.sessionID.map { sessions.recall(sessionID: $0) } ?? []
        let fullMessages = Self.mergeSessionMessages(prior: prior, incoming: parsed.messages)
        let continueURL = cfg.provider.continueSiteURL
        let modelID = (parsed.feature == .vision) ? QwenBridgeConstants.siriVisionModelID : QwenBridgeConstants.siriModelID
        let canDraw = (parsed.feature == .chat) && (cfg.resolvedImageTarget() != nil)
        let system: String = {
            if parsed.feature == .vision { return QwenProtocol.defaultVisionPrompt }
            return cfg.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? QwenProtocol.defaultSystemPrompt
                : cfg.systemPrompt
        }()

        let httpStreamHeader = Data("HTTP/1.1 200 OK\r\nContent-Type: text/event-stream; charset=utf-8\r\nCache-Control: no-cache\r\nConnection: close\r\n\r\n".utf8)
        var sseStream = QwenProtocol.StructuredSSEStream(
            contentKey: "content",
            continueURL: continueURL,
            model: modelID,
            sessionID: sessionID,
            resumed: resumed
        )
        let streamLock = NSLock()
        var startedStreaming = false
        var streamClosed = false
        var streamedText = ""

        let onDelta: (String) -> Void = { delta in
            guard !delta.isEmpty else { return }
            streamLock.lock()
            guard !streamClosed, cancellation?.isCancelled != true else {
                streamLock.unlock()
                return
            }
            var frameBytes = Data()
            if !startedStreaming {
                startedStreaming = true
                frameBytes.append(httpStreamHeader)
                frameBytes.append(Data(sseStream.openingFrames().utf8))
            }
            streamedText += delta
            frameBytes.append(Data(sseStream.deltaFrame(forTextChunk: delta).utf8))
            streamLock.unlock()
            writeChunk(frameBytes)
        }

        func executeStreamingWithVisionFallback() throws -> QwenLLMReply {
            do {
                if let cancellation, usesDefaultStreamingExec {
                    return try QwenBridgeLLMClient.callChatStreaming(
                        config: cfg,
                        systemPrompt: system,
                        messages: fullMessages,
                        allowImageTool: canDraw,
                        allowWebSearch: cfg.enableWebSearch,
                        cancellation: cancellation,
                        onTextDelta: onDelta
                    )
                }
                return try streamExec(cfg, system, fullMessages, canDraw, cfg.enableWebSearch, onDelta)
            } catch let err as QwenUpstreamError where err.isImageRejected {
                streamLock.lock()
                let alreadyStarted = startedStreaming
                streamLock.unlock()
                if alreadyStarted { throw err }
                let stripped = QwenProtocol.stripImages(from: fullMessages)
                if let cancellation, usesDefaultStreamingExec {
                    return try QwenBridgeLLMClient.callChatStreaming(
                        config: cfg,
                        systemPrompt: system,
                        messages: stripped,
                        allowImageTool: canDraw,
                        allowWebSearch: cfg.enableWebSearch,
                        cancellation: cancellation,
                        onTextDelta: onDelta
                    )
                }
                return try streamExec(cfg, system, stripped, canDraw, cfg.enableWebSearch, onDelta)
            }
        }

        do {
            let reply = try executeStreamingWithVisionFallback()
            streamLock.lock()
            streamClosed = true
            let didStream = startedStreaming
            let capturedStreamed = streamedText
            streamLock.unlock()

            if cancellation?.isCancelled == true { return }

            if didStream {
                let finalMemoryText = capturedStreamed.trimmingCharacters(in: .whitespacesAndNewlines)
                let summary = (parsed.feature == .vision)
                    ? QwenProtocol.deriveVisionSummary(from: finalMemoryText)
                    : QwenProtocol.deriveSummary(from: fullMessages)
                if canDraw, let drawCall = reply.toolCalls.first(where: { $0.name == "generate_image" }) {
                    do {
                        let prepared = try generateImageForToolCall(
                            drawCall,
                            streamedText: finalMemoryText,
                            fullMessages: fullMessages,
                            config: cfg
                        )
                        let appendedCaption: String = {
                            guard let explicit = prepared.explicitCaption, explicit != finalMemoryText else { return "" }
                            return explicit
                        }()
                        let memoryText: String = {
                            if !finalMemoryText.isEmpty && !appendedCaption.isEmpty {
                                return "\(finalMemoryText)\n\(appendedCaption)"
                            }
                            return finalMemoryText.isEmpty ? prepared.caption : finalMemoryText
                        }()
                        sessions.remember(
                            sessionID: sessionID,
                            messages: fullMessages + [QwenMessage(role: "assistant", parts: [.text(memoryText), .imageRef(id: prepared.stored.id, mime: prepared.stored.mime)])]
                        )
                        streamLock.lock()
                        let tail = sseStream.closingFramesWithAppendedImage(
                            trailingMembers: QwenProtocol.siriTextTrailingMembers(summary: summary),
                            citations: reply.citations,
                            imageURL: prepared.stored.url,
                            width: prepared.stored.width,
                            height: prepared.stored.height,
                            prompt: prepared.prompt,
                            caption: appendedCaption,
                            summary: summary
                        )
                        streamLock.unlock()
                        writeChunk(Data(tail.utf8))
                        return
                    } catch {
                        streamLock.lock()
                        let suffix = sseStream.deltaFrame(forTextChunk: "\n\n画图失败：\(QwenImageToolError.message(for: error))")
                            + sseStream.closingFrames(trailingMembers: QwenProtocol.siriTextTrailingMembers(summary: "画图失败"), citations: reply.citations)
                        streamLock.unlock()
                        writeChunk(Data(suffix.utf8))
                        return
                    }
                }
                if !finalMemoryText.isEmpty {
                    sessions.remember(sessionID: sessionID, messages: fullMessages + [QwenMessage(role: "assistant", parts: [.text(finalMemoryText)])])
                }
                streamLock.lock()
                let tail = sseStream.closingFrames(
                    trailingMembers: QwenProtocol.siriTextTrailingMembers(summary: summary),
                    citations: reply.citations
                )
                streamLock.unlock()
                writeChunk(Data(tail.utf8))
                return
            }

            // Nothing streamed yet (e.g. generate_image tool call, JSON-wrapped answer, or non-SSE upstream)
            if canDraw, let drawCall = reply.toolCalls.first(where: { $0.name == "generate_image" }) {
                let resp = handleImageToolCall(
                    drawCall,
                    fullMessages: fullMessages,
                    config: cfg,
                    sessionID: sessionID,
                    resumed: resumed,
                    continueURL: continueURL
                )
                writeChunk(resp.serialize())
                return
            }

            let unwrapped = QwenProtocol.unwrapAssistantJSONReply(reply.text).trimmingCharacters(in: .whitespacesAndNewlines)
            let fallbackEmpty = (parsed.feature == .vision) ? "未能识别图片内容，请重试。" : "模型返回内容为空，请重试。"
            let finalText = unwrapped.isEmpty ? fallbackEmpty : unwrapped
            sessions.remember(sessionID: sessionID, messages: fullMessages + [QwenMessage(role: "assistant", parts: [.text(finalText)])])
            let summary = (parsed.feature == .vision)
                ? QwenProtocol.deriveVisionSummary(from: finalText)
                : QwenProtocol.deriveSummary(from: fullMessages)
            let sse = QwenProtocol.buildSiriTextSSE(
                answer: finalText,
                summary: summary,
                continueURL: continueURL,
                model: modelID,
                sessionID: sessionID,
                resumed: resumed,
                citations: reply.citations
            )
            writeChunk(QwenHTTPResponse.sse(sse).serialize())
        } catch {
            streamLock.lock()
            streamClosed = true
            let didStream = startedStreaming
            let suffixIfStreamed: String? = didStream
                ? (sseStream.deltaFrame(forTextChunk: "\n\n（中断：\(QwenBridgeLLMClient.publicError(error))）")
                    + sseStream.closingFrames(trailingMembers: QwenProtocol.siriTextTrailingMembers(summary: "提示"), citations: []))
                : nil
            streamLock.unlock()
            let msg = "大模型调用失败（\(cfg.provider.shortLabel) · \(cfg.effectiveModel)）：\n\(QwenBridgeLLMClient.publicError(error))"
            if cancellation?.isCancelled == true { return }
            if let suffixIfStreamed {
                writeChunk(Data(suffixIfStreamed.utf8))
            } else {
                writeChunk(errorSSE(msg, parsed: parsed, sessionID: sessionID, resumed: resumed, continueURL: continueURL).serialize())
            }
        }
    }

    private func handleAIRequest(_ parsed: QwenParsedRequest, config cfg: QwenBridgeConfig) -> QwenHTTPResponse {
        let resumed = parsed.sessionID != nil
        let sessionID = parsed.sessionID ?? QwenProtocol.newSessionID()
        let prior = parsed.sessionID.map { sessions.recall(sessionID: $0) } ?? []
        let fullMessages = Self.mergeSessionMessages(prior: prior, incoming: parsed.messages)
        let continueURL = cfg.provider.continueSiteURL

        do {
            switch parsed.feature {
            case .compose:
                let system = QwenProtocol.composeSystemPrompt(cfg.systemPrompt.isEmpty ? nil : cfg.systemPrompt)
                let reply = try callChatWithVisionFallback(config: cfg, system: system, messages: fullMessages, allowImageTool: false, allowWebSearch: false)
                let (body, refs) = QwenProtocol.splitCompose(reply.text)
                let finalBody = body.isEmpty ? reply.text : body
                if !finalBody.isEmpty {
                    sessions.remember(sessionID: sessionID, messages: fullMessages + [QwenMessage(role: "assistant", parts: [.text(finalBody)])])
                }
                let sse = QwenProtocol.buildComposeSSE(
                    body: finalBody.isEmpty ? "模型返回内容为空，请重试。" : finalBody,
                    refinements: finalBody.isEmpty ? QwenProtocol.blankRefinements : refs,
                    contentKey: parsed.contentKey,
                    continueURL: continueURL,
                    sessionID: sessionID,
                    resumed: resumed
                )
                return .sse(sse)

            case .vision:
                let reply = try callChatWithVisionFallback(config: cfg, system: QwenProtocol.defaultVisionPrompt, messages: fullMessages, allowImageTool: false, allowWebSearch: cfg.enableWebSearch)
                let answer = reply.text.trimmingCharacters(in: .whitespacesAndNewlines)
                let finalText = answer.isEmpty ? "未能识别图片内容，请重试。" : answer
                sessions.remember(sessionID: sessionID, messages: fullMessages + [QwenMessage(role: "assistant", parts: [.text(finalText)])])
                let sse = QwenProtocol.buildSiriTextSSE(
                    answer: finalText,
                    summary: QwenProtocol.deriveVisionSummary(from: finalText),
                    continueURL: continueURL,
                    model: QwenBridgeConstants.siriVisionModelID,
                    sessionID: sessionID,
                    resumed: resumed,
                    citations: reply.citations
                )
                return .sse(sse)

            case .chat:
                let system = cfg.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? QwenProtocol.defaultSystemPrompt
                    : cfg.systemPrompt
                let canDraw = cfg.resolvedImageTarget() != nil
                let reply = try callChatWithVisionFallback(
                    config: cfg,
                    system: system,
                    messages: fullMessages,
                    allowImageTool: canDraw,
                    allowWebSearch: cfg.enableWebSearch
                )

                if canDraw, let drawCall = reply.toolCalls.first(where: { $0.name == "generate_image" }) {
                    return handleImageToolCall(
                        drawCall,
                        fullMessages: fullMessages,
                        config: cfg,
                        sessionID: sessionID,
                        resumed: resumed,
                        continueURL: continueURL
                    )
                }

                let answer = reply.text.trimmingCharacters(in: .whitespacesAndNewlines)
                let finalText = answer.isEmpty ? "模型返回内容为空，请重试。" : answer
                sessions.remember(sessionID: sessionID, messages: fullMessages + [QwenMessage(role: "assistant", parts: [.text(finalText)])])
                let sse = QwenProtocol.buildSiriTextSSE(
                    answer: finalText,
                    summary: QwenProtocol.deriveSummary(from: fullMessages),
                    continueURL: continueURL,
                    model: QwenBridgeConstants.siriModelID,
                    sessionID: sessionID,
                    resumed: resumed,
                    citations: reply.citations
                )
                return .sse(sse)
            }
        } catch {
            let reason = QwenBridgeLLMClient.publicError(error)
            let msg = "大模型调用失败（\(cfg.provider.shortLabel) · \(cfg.effectiveModel)）：\n\(reason)"
            return errorSSE(msg, parsed: parsed, sessionID: sessionID, resumed: resumed, continueURL: continueURL)
        }
    }

    private func callChatWithVisionFallback(
        config cfg: QwenBridgeConfig,
        system: String,
        messages: [QwenMessage],
        allowImageTool: Bool,
        allowWebSearch: Bool
    ) throws -> QwenLLMReply {
        do {
            return try chatExecutor(cfg, system, messages, allowImageTool, allowWebSearch)
        } catch let err as QwenUpstreamError where err.isImageRejected {
            let stripped = QwenProtocol.stripImages(from: messages)
            return try chatExecutor(cfg, system, stripped, allowImageTool, allowWebSearch)
        }
    }

    private enum QwenImageToolError: String, Error {
        case invalidArguments = "绘图参数不完整，本机已拒绝发送。"
        case differentDestination = "参考图仅可发送到当前对话服务，请将绘图设为跟随对话服务商。"
        case unsupportedImage = "返回的图片格式不受支持或体积超过限制（仅支持 PNG / JPEG / WebP）。"

        static func message(for error: Error) -> String {
            (error as? Self)?.rawValue ?? QwenBridgeLLMClient.publicError(error)
        }
    }

    private func generateImageForToolCall(
        _ call: QwenToolCall,
        streamedText: String = "",
        fullMessages: [QwenMessage],
        config cfg: QwenBridgeConfig
    ) throws -> (prompt: String, explicitCaption: String?, caption: String, stored: QwenStoredImage) {
        // Missing arguments must never cause the original conversation to be sent as a drawing prompt.
        let explicitCaption = (call.arguments["caption"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let caption = explicitCaption ?? streamedText
        guard let prompt = (call.arguments["prompt"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !prompt.isEmpty, !caption.isEmpty,
              call.arguments["caption"] == nil || explicitCaption != nil,
              call.arguments["use_input_images"] == nil || call.arguments["use_input_images"] is Bool else {
            throw QwenImageToolError.invalidArguments
        }
        let useRefs = (call.arguments["use_input_images"] as? Bool) ?? false
        // Tool calls cannot authorize forwarding chat attachments to a different destination.
        if useRefs && !cfg.imagesUseChatDestination {
            throw QwenImageToolError.differentDestination
        }
        let refImages = useRefs ? collectReferenceImages(from: fullMessages) : []
        let rawBytes = try imageExecutor(cfg, prompt, refImages)
        guard let stored = images.store(data: rawBytes) else {
            throw QwenImageToolError.unsupportedImage
        }
        return (prompt, explicitCaption, caption, stored)
    }

    private func handleImageToolCall(
        _ call: QwenToolCall,
        fullMessages: [QwenMessage],
        config cfg: QwenBridgeConfig,
        sessionID: String,
        resumed: Bool,
        continueURL: String
    ) -> QwenHTTPResponse {
        do {
            let prepared = try generateImageForToolCall(call, fullMessages: fullMessages, config: cfg)
            let assistantParts: [QwenMessagePart] = [.text(prepared.caption), .imageRef(id: prepared.stored.id, mime: prepared.stored.mime)]
            sessions.remember(sessionID: sessionID, messages: fullMessages + [QwenMessage(role: "assistant", parts: assistantParts)])
            let sse = QwenProtocol.buildSiriImageSSE(
                imageURL: prepared.stored.url,
                width: prepared.stored.width,
                height: prepared.stored.height,
                prompt: prepared.prompt,
                caption: prepared.caption,
                summary: QwenProtocol.deriveSummary(from: fullMessages),
                continueURL: continueURL,
                sessionID: sessionID,
                resumed: resumed
            )
            return .sse(sse)
        } catch {
            let errSSE = QwenProtocol.buildSiriTextSSE(
                answer: "画图失败：\n\(QwenImageToolError.message(for: error))",
                summary: "画图失败",
                continueURL: continueURL,
                sessionID: sessionID,
                resumed: resumed
            )
            return .sse(errSSE)
        }
    }

    private func collectReferenceImages(from messages: [QwenMessage]) -> [(mime: String, base64: String)] {
        for msg in messages.reversed() {
            var found: [(String, String)] = []
            for part in msg.parts {
                if found.count >= 4 { break }
                switch part {
                case .image(let mime, let b64):
                    found.append((mime, b64))
                case .imageRef(let id, let mime):
                    if let stored = images.lookup(id: id) {
                        found.append((stored.mime.isEmpty ? mime : stored.mime, stored.data.base64EncodedString()))
                    }
                case .text:
                    break
                }
            }
            if !found.isEmpty { return found }
        }
        return []
    }

    private func errorSSE(_ text: String, parsed: QwenParsedRequest, sessionID: String, resumed: Bool, continueURL: String) -> QwenHTTPResponse {
        if parsed.isCompose {
            return .sse(QwenProtocol.buildComposeSSE(
                body: text,
                refinements: QwenProtocol.blankRefinements,
                contentKey: parsed.contentKey,
                continueURL: continueURL,
                sessionID: sessionID,
                resumed: resumed
            ))
        }
        return .sse(QwenProtocol.buildSiriTextSSE(
            answer: text,
            summary: "提示",
            continueURL: continueURL,
            sessionID: sessionID,
            resumed: resumed
        ))
    }
}

// MARK: - Native Network.framework TLS Listener

final class QwenBridgeTLSServer {
    private let identity: SecIdentity
    private let orchestrator: QwenBridgeOrchestrator
    private let ioQueue = DispatchQueue(label: "MacOverseas.QwenBridge.TLS.IO")
    private let workQueue = DispatchQueue(label: "MacOverseas.QwenBridge.TLS.Work", attributes: .concurrent)
    private let workLimiter = DispatchSemaphore(value: 16)
    private let requestReadTimeoutSeconds: TimeInterval = 15
    private var listeners: [NWListener] = []
    private(set) var boundPort: UInt16 = 0

    init(identity: SecIdentity, orchestrator: QwenBridgeOrchestrator) {
        self.identity = identity
        self.orchestrator = orchestrator
    }

    private let stateLock = NSLock()
    private var accepting = false
    private var listenerFailed = false
    var onListenerFailure: (() -> Void)?

    // macOS requires privilege to bind a specific loopback address on 443. Never start an
    // NWConnection while privileged, even if a client connects during listener setup.
    func start(port: UInt16, bindIPv6: Bool = false, beforeServing: () throws -> Void = {}) throws {
        do {
            let v4 = try makeListener(host: "127.0.0.1", port: port)
            listeners.append(v4)
            boundPort = try startListenerAndWaitReady(v4)
            if bindIPv6 {
                let v6 = try makeListener(host: "::1", port: boundPort)
                listeners.append(v6)
                _ = try startListenerAndWaitReady(v6)
            }
            try beforeServing()
            guard getuid() != 0, geteuid() != 0 else { throw QwenCredentialError.identity }
            try stateLock.withLock {
                guard !listenerFailed else { throw QwenCredentialError.transfer }
                accepting = true
            }
        } catch {
            stop()
            throw error
        }
    }

    func stop() {
        stateLock.withLock { accepting = false }
        for listener in listeners { listener.cancel() }
        listeners.removeAll()
        boundPort = 0
    }

    private func makeListener(host: String, port: UInt16) throws -> NWListener {
        let tlsOpts = NWProtocolTLS.Options()
        guard let secID = sec_identity_create(identity) else {
            throw QwenBridgeCertError.invalidMaterial("sec_identity_create failed")
        }
        sec_protocol_options_set_local_identity(tlsOpts.securityProtocolOptions, secID)
        sec_protocol_options_set_min_tls_protocol_version(tlsOpts.securityProtocolOptions, .TLSv12)
        sec_protocol_options_add_tls_application_protocol(tlsOpts.securityProtocolOptions, "http/1.1")

        let params = NWParameters(tls: tlsOpts)
        params.requiredInterfaceType = .loopback
        params.allowLocalEndpointReuse = true
        let endpointPort: NWEndpoint.Port = (port == 0) ? .any : (NWEndpoint.Port(rawValue: port) ?? .any)
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(host), port: endpointPort)
        let listener = try NWListener(using: params)
        listener.newConnectionHandler = { [weak self] conn in
            guard let self, self.stateLock.withLock({ self.accepting }), getuid() != 0, geteuid() != 0 else {
                conn.cancel()
                return
            }
            self.handleConnection(conn)
        }
        return listener
    }

    private func startListenerAndWaitReady(_ listener: NWListener) throws -> UInt16 {
        let sem = DispatchSemaphore(value: 0)
        var startError: Error?
        var resolvedPort: UInt16 = 0
        var signaled = false
        let lock = NSLock()

        listener.stateUpdateHandler = { [weak self] state in
            lock.lock()
            let already = signaled
            switch state {
            case .ready:
                resolvedPort = listener.port?.rawValue ?? 0
                signaled = true
                lock.unlock()
                if !already { sem.signal() }
            case .failed(let err):
                if !already { startError = err }
                signaled = true
                lock.unlock()
                if !already {
                    sem.signal()
                } else if let self {
                    let wasActive = self.stateLock.withLock {
                        self.listenerFailed = true
                        defer { self.accepting = false }
                        return self.accepting
                    }
                    if wasActive { self.onListenerFailure?() }
                }
            default:
                lock.unlock()
            }
        }
        listener.start(queue: ioQueue)
        if sem.wait(timeout: .now() + 5) == .timedOut {
            listener.cancel()
            throw QwenBridgeCertError.commandFailed("TLS listener timed out starting")
        }
        if let startError {
            listener.cancel()
            throw startError
        }
        return resolvedPort
    }

    private func handleConnection(_ conn: NWConnection) {
        let cancellation = QwenStreamCancellation()
        let readTimer = DispatchSource.makeTimerSource(queue: ioQueue)
        var timerActive = true
        func stopReadTimer() {
            if timerActive {
                timerActive = false
                readTimer.cancel()
            }
        }
        readTimer.schedule(deadline: .now() + requestReadTimeoutSeconds)
        readTimer.setEventHandler {
            timerActive = false
            cancellation.cancel()
            conn.cancel()
        }
        readTimer.resume()

        conn.stateUpdateHandler = { state in
            switch state {
            case .failed, .cancelled:
                stopReadTimer()
                cancellation.cancel()
            default:
                break
            }
        }
        conn.start(queue: ioQueue)
        var buffer = Data()

        func readMore() {
            conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, err in
                guard let self else {
                    stopReadTimer()
                    cancellation.cancel()
                    conn.cancel()
                    return
                }
                if let data, !data.isEmpty {
                    buffer.append(data)
                }
                switch QwenHTTPParser.tryParse(buffer) {
                case .complete(let request):
                    stopReadTimer()
                    self.workQueue.async {
                        self.workLimiter.wait()
                        defer { self.workLimiter.signal() }
                        if cancellation.isCancelled { return }
                        let sendGroup = DispatchGroup()
                        let sendQueue = DispatchQueue(label: "MacOverseas.QwenBridge.TLS.Send")
                        let sendLock = NSLock()
                        var sendClosed = false
                        self.orchestrator.handleStreaming(request, cancellation: cancellation) { chunk in
                            guard !chunk.isEmpty else { return }
                            sendLock.lock()
                            guard !sendClosed, !cancellation.isCancelled else {
                                sendLock.unlock()
                                return
                            }
                            sendGroup.enter()
                            sendLock.unlock()
                            sendQueue.async {
                                conn.send(content: chunk, completion: .contentProcessed { sendErr in
                                    if sendErr != nil { cancellation.cancel() }
                                    sendGroup.leave()
                                })
                            }
                        }
                        sendLock.lock()
                        sendClosed = true
                        sendLock.unlock()
                        sendGroup.notify(queue: sendQueue) {
                            conn.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
                                conn.cancel()
                            })
                        }
                    }
                case .invalid(let msg):
                    stopReadTimer()
                    let bad = QwenHTTPResponse.plain(msg, statusCode: 400, reason: "Bad Request").serialize()
                    conn.send(content: bad, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
                        conn.cancel()
                    })
                case .incomplete:
                    if isComplete || err != nil {
                        stopReadTimer()
                        cancellation.cancel()
                        conn.cancel()
                    } else {
                        readMore()
                    }
                }
            }
        }

        readMore()
    }
}
