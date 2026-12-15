import Foundation
import Network
import WebKit

private nonisolated let boqBaseURL = "https://antigravity.google.com"
private nonisolated let boqRpcServicePath = "/$rpc/devtools_jetski_boq_api_proto.ApiService/"
private nonisolated let antigravityTestHeaderKey = "x-antigravity-test-72e4dd1c-e8ae-4e97-873b-c3d3a01b735d"
private nonisolated let boqPublicApiKey = "AIzaSyCUicsvglkMf8CM2MPlGjopIcIxu3VJEDU"

nonisolated struct BoqRpcError: Error, LocalizedError, Sendable {
    let message: String
    let authRequired: Bool
    let statusCode: Int

    init(_ message: String, authRequired: Bool = false, statusCode: Int = 0) {
        self.message = message
        self.authRequired = authRequired
        self.statusCode = statusCode
    }

    var errorDescription: String? { message }
}

nonisolated protocol StreamHandle: Sendable {
    func cancel()
}

nonisolated struct StreamCallbacks: Sendable {
    let onMessage: @MainActor @Sendable (Data) -> Void
    let onError: @MainActor @Sendable (BoqRpcError) -> Void
    let onClose: @MainActor @Sendable () -> Void
}

/// 远程桌面传输层统一抽象（Boq HTTP/2 中继与后续直连扩展）
nonisolated protocol RemoteTransport: Sendable {
    func listInstances() async throws -> [RemoteInstance]
    func unaryRpc(instanceUuid: String, rpcPath: String, requestBytes: Data) async throws -> Data
    func openStreamRpc(
        instanceUuid: String,
        rpcPath: String,
        requestBytes: Data,
        callbacks: StreamCallbacks
    ) -> StreamHandle
}

// MARK: - URLSession 辅助委托（禁用 Boq 302 重定向与流式增量解码）

private nonisolated final class BoqNoRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        // 拦截 302/303 跳转，避免直接重定向至 Google 登录 HTML 页面
        completionHandler(nil)
    }
}

private nonisolated final class BoqStreamTaskState: @unchecked Sendable {
    let lock = NSLock()
    let shortName: String
    let cookie: String
    let callbacks: StreamCallbacks
    let openUptimeMs: Int64

    var task: URLSessionDataTask?
    var cancelled = false
    var httpCode = 0
    var locationHeader = ""
    var contentType = ""
    var receivedHeaderAuthError = false
    var streamErrorMessage: String?
    var errorPreview = ""
    let frameDecoder = ConnectFrameDecoder()
    var jsonParser: BoqStreamJsonParser!

    init(
        shortName: String,
        cookie: String,
        callbacks: StreamCallbacks,
        openUptimeMs: Int64
    ) {
        self.shortName = shortName
        self.cookie = cookie
        self.callbacks = callbacks
        self.openUptimeMs = openUptimeMs
    }

    func isCancelledSync() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func setTaskAndRegisterIfNotCancelled(_ dataTask: URLSessionDataTask, register: (BoqStreamTaskState, URLSessionDataTask) -> Void) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if cancelled { return false }
        task = dataTask
        register(self, dataTask)
        return true
    }

    func cancel() {
        let taskToCancel: URLSessionDataTask?
        lock.lock()
        let wasCancelled = cancelled
        cancelled = true
        taskToCancel = task
        task = nil
        lock.unlock()

        if !wasCancelled {
            taskToCancel?.cancel()
        }
    }
}

private nonisolated final class BoqStreamHandle: StreamHandle, @unchecked Sendable {
    private let state: BoqStreamTaskState

    init(state: BoqStreamTaskState) {
        self.state = state
    }

    func cancel() {
        state.cancel()
    }
}

private nonisolated final class BoqStreamSessionDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let mapLock = NSLock()
    private var statesByTaskId: [Int: BoqStreamTaskState] = [:]

    func register(_ state: BoqStreamTaskState, for task: URLSessionDataTask) {
        mapLock.lock()
        statesByTaskId[task.taskIdentifier] = state
        mapLock.unlock()
    }

    private func getState(for task: URLSessionTask) -> BoqStreamTaskState? {
        mapLock.lock()
        let st = statesByTaskId[task.taskIdentifier]
        mapLock.unlock()
        return st
    }

    private func removeState(for task: URLSessionTask) -> BoqStreamTaskState? {
        mapLock.lock()
        let st = statesByTaskId.removeValue(forKey: task.taskIdentifier)
        mapLock.unlock()
        return st
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        if let state = getState(for: dataTask), let http = response as? HTTPURLResponse {
            let loc = (http.value(forHTTPHeaderField: "Location") ?? "").lowercased()
            let ct = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            state.lock.lock()
            state.httpCode = http.statusCode
            state.locationHeader = loc
            state.contentType = ct
            state.receivedHeaderAuthError = loc.contains("accounts.google.") || ct.contains("text/html")
            state.lock.unlock()
        }
        completionHandler(.allow)
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive data: Data
    ) {
        guard let state = getState(for: dataTask), !data.isEmpty else { return }

        state.lock.lock()
        if state.cancelled {
            state.lock.unlock()
            return
        }
        if state.errorPreview.count < 512 {
            let take = min(data.count, 512 - state.errorPreview.count)
            state.errorPreview.append(utf8Decode(Data(data.prefix(take))))
        }
        let canParse = (200...299).contains(state.httpCode) && !state.receivedHeaderAuthError
        if canParse {
            state.jsonParser.pushBytes(data)
        }
        state.lock.unlock()
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        guard let state = removeState(for: task) else { return }

        state.lock.lock()
        let isCancelled = state.cancelled
        let httpCode = state.httpCode
        let headerAuthErr = state.receivedHeaderAuthError
        let preview = state.errorPreview
        let callbacks = state.callbacks
        if !isCancelled && error == nil && (200...299).contains(httpCode) && !headerAuthErr {
            state.jsonParser.finish()
        }
        let streamErrMsg = state.streamErrorMessage
        state.lock.unlock()

        if isCancelled { return }

        if let err = error {
            let nsErr = err as NSError
            if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled {
                return
            }
            let rpcErr = BoqRpcError("流连接中断：\(err.localizedDescription)", authRequired: false, statusCode: httpCode)
            Task { @MainActor in
                callbacks.onError(rpcErr)
            }
            return
        }

        let lowerPreview = preview.lowercased()
        let isAuthFailure = headerAuthErr ||
            httpCode == 401 ||
            httpCode == 302 ||
            httpCode == 303 ||
            BoqHttpClient.looksLikeLoginHtml(preview) ||
            (httpCode == 403 && !lowerPreview.contains("api key") && !lowerPreview.contains("unregistered"))

        if isAuthFailure {
            let rpcErr = BoqRpcError("Google 登录态已过期，请重新登录", authRequired: true, statusCode: httpCode)
            Task { @MainActor in
                callbacks.onError(rpcErr)
            }
            return
        }

        if !(200...299).contains(httpCode) {
            let rpcErr = BoqRpcError("中继流响应异常 (HTTP \(httpCode))", authRequired: false, statusCode: httpCode)
            Task { @MainActor in
                callbacks.onError(rpcErr)
            }
            return
        }

        if let errMsg = streamErrMsg {
            let isAuth = errMsg.lowercased().contains("unauthenticated")
            let rpcErr = BoqRpcError(errMsg, authRequired: isAuth, statusCode: httpCode)
            Task { @MainActor in
                callbacks.onError(rpcErr)
            }
            return
        }

        Task { @MainActor in
            callbacks.onClose()
        }
    }
}

// MARK: - Boq HTTP 客户端

/// 基于 URLSession + WKHTTPCookieStore + ProxyConfiguration 的 Boq HTTP/2 中继客户端
nonisolated final class BoqHttpClient: RemoteTransport, @unchecked Sendable {
    private let proxyProvider: @Sendable () -> (config: ProxyConfiguration?, generation: Int)
    private let cookieProvider: @Sendable () async -> String

    private let sessionLock = NSLock()
    private var cachedGeneration: Int = Int.min
    private var cachedUnarySession: URLSession?
    private var cachedStreamSession: URLSession?
    private var cachedImageSession: URLSession?

    private let noRedirectDelegate = BoqNoRedirectDelegate()
    private let streamDelegate = BoqStreamSessionDelegate()
    private var isClosed = false

    init(
        proxyProvider: @escaping @Sendable () -> (config: ProxyConfiguration?, generation: Int),
        cookieProvider: @escaping @Sendable () async -> String = { await BoqHttpClient.fetchWebCookieHeader() }
    ) {
        self.proxyProvider = proxyProvider
        self.cookieProvider = cookieProvider
    }

    func hasGoogleSessionCookie() async -> Bool {
        let cookie = await cookieProvider()
        return Self.containsGoogleSessionCookie(cookie)
    }

    func unaryRpc(_ instanceUuid: String, _ rpcPath: String, _ requestBytes: Data) async throws -> Data {
        try await unaryRpc(instanceUuid: instanceUuid, rpcPath: rpcPath, requestBytes: requestBytes)
    }

    private func requireGoogleCookie() async throws -> String {
        let cookie = await cookieProvider()
        guard Self.containsGoogleSessionCookie(cookie) else {
            throw BoqRpcError("尚未登录 Google 账号或登录态已过期", authRequired: true, statusCode: 401)
        }
        return cookie
    }

    private func obtainSessions() -> (unary: URLSession, stream: URLSession, image: URLSession) {
        let current = proxyProvider()
        sessionLock.lock()
        defer { sessionLock.unlock() }

        if let u = cachedUnarySession,
           let s = cachedStreamSession,
           let i = cachedImageSession,
           cachedGeneration == current.generation {
            return (u, s, i)
        }

        cachedUnarySession?.finishTasksAndInvalidate()
        cachedStreamSession?.invalidateAndCancel()
        cachedImageSession?.finishTasksAndInvalidate()

        func makeConfig(timeoutRequest: TimeInterval) -> URLSessionConfiguration {
            let cfg = URLSessionConfiguration.ephemeral
            cfg.httpShouldSetCookies = false
            cfg.httpCookieAcceptPolicy = .never
            cfg.urlCache = nil
            cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
            cfg.timeoutIntervalForRequest = timeoutRequest
            cfg.timeoutIntervalForResource = timeoutRequest == 0 ? 0 : max(timeoutRequest * 2, 60)
            cfg.httpMaximumConnectionsPerHost = 6
            if let proxyConfig = current.config {
                cfg.proxyConfigurations = [proxyConfig]
            } else {
                cfg.proxyConfigurations = []
            }
            return cfg
        }

        let unary = URLSession(
            configuration: makeConfig(timeoutRequest: 30),
            delegate: noRedirectDelegate,
            delegateQueue: nil
        )
        let stream = URLSession(
            configuration: makeConfig(timeoutRequest: 0),
            delegate: streamDelegate,
            delegateQueue: nil
        )
        let image = URLSession(
            configuration: makeConfig(timeoutRequest: 12),
            delegate: nil,
            delegateQueue: nil
        )

        cachedGeneration = current.generation
        cachedUnarySession = unary
        cachedStreamSession = stream
        cachedImageSession = image
        return (unary, stream, image)
    }

    private func buildRequest(
        url: URL,
        body: String,
        cookie: String,
        isStreaming: Bool?,
        timeout: TimeInterval
    ) -> URLRequest {
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.httpMethod = "POST"
        req.httpBody = utf8Encode(body)

        req.setValue("application/json+protobuf; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue(AppConstants.platformSafariUA, forHTTPHeaderField: "User-Agent")
        req.setValue("zh-CN,zh;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")
        req.setValue("empty", forHTTPHeaderField: "Sec-Fetch-Dest")
        req.setValue("cors", forHTTPHeaderField: "Sec-Fetch-Mode")
        req.setValue("same-origin", forHTTPHeaderField: "Sec-Fetch-Site")
        req.setValue("grpc-web-javascript/0.1", forHTTPHeaderField: "X-User-Agent")
        req.setValue(boqBaseURL, forHTTPHeaderField: "X-Origin")
        req.setValue(boqBaseURL, forHTTPHeaderField: "X-Referer")
        req.setValue(boqBaseURL, forHTTPHeaderField: "Origin")
        req.setValue("\(boqBaseURL)/", forHTTPHeaderField: "Referer")
        req.setValue(cookie, forHTTPHeaderField: "Cookie")
        req.setValue("*/*", forHTTPHeaderField: "Accept")

        let authHeader = buildGoogleFirstPartyAuthHeader(rawCookie: cookie, origin: boqBaseURL)
        if !authHeader.isEmpty {
            req.setValue(authHeader, forHTTPHeaderField: "Authorization")
            req.setValue("0", forHTTPHeaderField: "X-Goog-AuthUser")
        }
        req.setValue(boqPublicApiKey, forHTTPHeaderField: "X-Goog-Api-Key")
        req.setValue("true", forHTTPHeaderField: antigravityTestHeaderKey)
        if let isStreaming {
            req.setValue(isStreaming ? "true" : "false", forHTTPHeaderField: "x-is-streaming")
            req.setValue(AppConstants.antigravityRemoteUA, forHTTPHeaderField: "x-jetski-remote-control-user-agent")
        }
        return req
    }

    func listInstances() async throws -> [RemoteInstance] {
        let cookie = try await requireGoogleCookie()
        guard let url = URL(string: "\(boqBaseURL)\(boqRpcServicePath)ListInstances") else {
            throw BoqRpcError("无效的 ListInstances 地址")
        }
        let body = buildListInstancesBody()
        let rawText = try await postJsonText(url: url, body: body, cookie: cookie, isStreaming: nil, timeout: 20)
        return parseListInstancesResponse(rawText)
    }

    func unaryRpc(instanceUuid: String, rpcPath: String, requestBytes: Data) async throws -> Data {
        let cookie = try await requireGoogleCookie()
        let shortName = Self.extractRpcShortName(rpcPath)
        let encodedName = shortName.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? shortName
        guard let url = URL(string: "\(boqBaseURL)\(boqRpcServicePath)ProxyCommand?$unique=\(encodedName)") else {
            throw BoqRpcError("无效的 ProxyCommand 地址")
        }
        let body = buildProxyCommandBody(
            instanceUuid: instanceUuid,
            rpcPath: rpcPath,
            payloadBytes: requestBytes,
            isStreaming: false,
            userAgent: AppConstants.antigravityRemoteUA
        )
        let rawText = try await postJsonText(url: url, body: body, cookie: cookie, isStreaming: false, timeout: 30)
        let decoded = parseProxyCommandResponse(rawText)
        return decoded.payload
    }

    func openStreamRpc(
        instanceUuid: String,
        rpcPath: String,
        requestBytes: Data,
        callbacks: StreamCallbacks
    ) -> StreamHandle {
        let shortName = Self.extractRpcShortName(rpcPath)
        let encodedName = shortName.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? shortName
        let state = BoqStreamTaskState(
            shortName: shortName,
            cookie: "",
            callbacks: callbacks,
            openUptimeMs: Int64(ProcessInfo.processInfo.systemUptime * 1000)
        )
        let handle = BoqStreamHandle(state: state)

        Task.detached { [weak self] in
            guard let self else { return }
            let cookie: String
            do {
                cookie = try await self.requireGoogleCookie()
            } catch let err as BoqRpcError {
                await MainActor.run {
                    if !state.isCancelledSync() {
                        callbacks.onError(err)
                    }
                }
                return
            } catch {
                return
            }

            if state.isCancelledSync() { return }

            guard let url = URL(string: "\(boqBaseURL)\(boqRpcServicePath)StreamProxyCommand?$unique=\(encodedName)") else {
                await MainActor.run {
                    callbacks.onError(BoqRpcError("无效的流请求地址"))
                }
                return
            }

            let framedRequest = encodeConnectFrame(requestBytes, flags: ConnectFlags.data)
            let body = buildProxyCommandBody(
                instanceUuid: instanceUuid,
                rpcPath: rpcPath,
                payloadBytes: framedRequest,
                isStreaming: true,
                userAgent: AppConstants.antigravityRemoteUA
            )

            // 绑定流式 JSON 帧回调（外层已持有 state.lock）
            state.jsonParser = BoqStreamJsonParser(
                onFrame: { decoded in
                    if state.cancelled || decoded.payload.isEmpty { return }
                    let frames = state.frameDecoder.push(decoded.payload)
                    for frame in frames {
                        if frame.flags == ConnectFlags.data {
                            let msgBytes = frame.payload
                            Task { @MainActor in
                                if !state.isCancelledSync() {
                                    callbacks.onMessage(msgBytes)
                                }
                            }
                        } else if frame.flags == ConnectFlags.endStream {
                            if let endErr = parseConnectEndError(frame.payload) {
                                state.streamErrorMessage = endErr
                            }
                        }
                    }
                },
                onStatus: { status in
                    if status.code != 0 {
                        state.streamErrorMessage = status.message.isEmpty ? "gRPC error \(status.code)" : status.message
                    }
                }
            )

            let (_, streamSession, _) = self.obtainSessions()
            let req = self.buildRequest(
                url: url,
                body: body,
                cookie: cookie,
                isStreaming: true,
                timeout: 0
            )
            let dataTask = streamSession.dataTask(with: req)

            let registered = state.setTaskAndRegisterIfNotCancelled(dataTask) { st, dt in
                self.streamDelegate.register(st, for: dt)
            }
            if !registered {
                dataTask.cancel()
                return
            }

            dataTask.resume()
        }

        return handle
    }

    private func postJsonText(
        url: URL,
        body: String,
        cookie: String,
        isStreaming: Bool?,
        timeout: TimeInterval
    ) async throws -> String {
        let (unarySession, _, _) = obtainSessions()
        let req = buildRequest(url: url, body: body, cookie: cookie, isStreaming: isStreaming, timeout: timeout)
        do {
            let (data, response) = try await unarySession.data(for: req)
            guard let http = response as? HTTPURLResponse else {
                throw BoqRpcError("中继返回了非 HTTP 响应")
            }
            let code = http.statusCode
            let rawText = utf8Decode(data)
            let lowerRaw = rawText.lowercased()
            let loc = (http.value(forHTTPHeaderField: "Location") ?? "").lowercased()

            let isAuthFailure = code == 401 ||
                code == 302 ||
                code == 303 ||
                loc.contains("accounts.google.") ||
                Self.looksLikeLoginHtml(rawText) ||
                (code == 403 && !lowerRaw.contains("api key") && !lowerRaw.contains("unregistered"))

            if isAuthFailure {
                throw BoqRpcError("Google 登录态已失效，请重新登录", authRequired: true, statusCode: code)
            }
            guard (200...299).contains(code) else {
                throw BoqRpcError("中继请求失败 (HTTP \(code))", authRequired: false, statusCode: code)
            }
            return rawText
        } catch let err as BoqRpcError {
            throw err
        } catch {
            throw BoqRpcError("网络请求失败：\(error.localizedDescription)")
        }
    }

    func fetchImageBytes(imageUrl: String) async -> Data? {
        let rawInput = imageUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawInput.isEmpty else { return nil }
        if rawInput.lowercased().hasPrefix("data:"), let commaIdx = rawInput.firstIndex(of: ",") {
            let header = rawInput[..<commaIdx].lowercased()
            guard header.contains("base64") else { return nil }
            let bodyStart = rawInput.index(after: commaIdx)
            let decoded = base64Decode(String(rawInput[bodyStart...]))
            return (decoded.isEmpty || decoded.count > 2 * 1024 * 1024) ? nil : decoded
        }

        let cleanUrlStr: String
        if rawInput.hasPrefix("//") {
            cleanUrlStr = "https:\(rawInput)"
        } else if rawInput.lowercased().hasPrefix("http://") {
            cleanUrlStr = "https://" + String(rawInput.dropFirst(7))
        } else if rawInput.lowercased().hasPrefix("https://") {
            cleanUrlStr = rawInput
        } else {
            return nil
        }

        guard let url = URL(string: cleanUrlStr) else { return nil }
        let (_, _, imageSession) = obtainSessions()
        var req = URLRequest(url: url, timeoutInterval: 12)
        req.setValue(AppConstants.platformSafariUA, forHTTPHeaderField: "User-Agent")
        req.setValue("image/avif,image/webp,image/apng,image/*,*/*;q=0.8", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await imageSession.data(for: req)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  !data.isEmpty,
                  data.count <= 2 * 1024 * 1024 else {
                return nil
            }
            return data
        } catch {
            return nil
        }
    }

    func close() {
        sessionLock.lock()
        isClosed = true
        let u = cachedUnarySession
        let s = cachedStreamSession
        let i = cachedImageSession
        cachedUnarySession = nil
        cachedStreamSession = nil
        cachedImageSession = nil
        sessionLock.unlock()

        u?.invalidateAndCancel()
        s?.invalidateAndCancel()
        i?.invalidateAndCancel()
    }

    // MARK: - WebKit Cookie 管理与检测

    @MainActor
    static func fetchWebCookieHeader() async -> String {
        let store = WKWebsiteDataStore.default().httpCookieStore
        let cookies = await store.allCookies()
        return filterGoogleCookiesHeader(cookies, host: "antigravity.google.com", path: "/")
    }

    @MainActor
    static func hasGoogleSessionCookie() async -> Bool {
        let cookie = await fetchWebCookieHeader()
        return containsGoogleSessionCookie(cookie)
    }

    @MainActor
    static func clearGoogleCookies() async {
        let store = WKWebsiteDataStore.default().httpCookieStore
        let cookies = await store.allCookies()
        for cookie in cookies {
            let d = cookie.domain.lowercased()
            if d.contains("google.") || d.contains("googleusercontent.") || d.contains("youtube.") {
                await store.deleteCookie(cookie)
            }
        }
    }

    static func filterGoogleCookiesHeader(
        _ cookies: [HTTPCookie],
        host: String,
        path: String,
        now: Date = Date()
    ) -> String {
        let lowerHost = host.lowercased()
        var bestByName: [String: HTTPCookie] = [:]
        for cookie in cookies {
            if let exp = cookie.expiresDate, exp <= now {
                continue
            }
            let cDomain = cookie.domain.lowercased()
            let domainMatches: Bool
            if cDomain.hasPrefix(".") {
                let bare = String(cDomain.dropFirst())
                domainMatches = lowerHost == bare || lowerHost.hasSuffix(cDomain)
            } else {
                domainMatches = lowerHost == cDomain
            }
            guard domainMatches else { continue }

            let cPath = cookie.path.isEmpty ? "/" : cookie.path
            guard cPath == "/" || path.hasPrefix(cPath) else { continue }

            if let existing = bestByName[cookie.name] {
                if cookie.domain.count > existing.domain.count ||
                    (cookie.domain.count == existing.domain.count && cookie.path.count > existing.path.count) {
                    bestByName[cookie.name] = cookie
                }
            } else {
                bestByName[cookie.name] = cookie
            }
        }
        return bestByName.values
            .sorted { $0.name < $1.name }
            .map { "\($0.name)=\($0.value)" }
            .joined(separator: "; ")
    }

    static func containsGoogleSessionCookie(_ rawCookie: String) -> Bool {
        let trimmed = rawCookie.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return trimmed.contains("SID=") ||
            trimmed.contains("__Secure-1PSID=") ||
            trimmed.contains("__Secure-3PSID=") ||
            trimmed.contains("APISID=")
    }

    static func looksLikeLoginHtml(_ text: String) -> Bool {
        let head = String(text.prefix(512)).lowercased()
        return head.contains("<!doctype html") ||
            head.contains("<html") ||
            head.contains("accounts.google.") ||
            head.contains("service=antigravity")
    }

    private static func extractRpcShortName(_ rpcPath: String) -> String {
        if let idx = rpcPath.lastIndex(of: "/"), idx < rpcPath.index(before: rpcPath.endIndex) {
            return String(rpcPath[rpcPath.index(after: idx)...])
        }
        return "UnknownRpc"
    }
}
