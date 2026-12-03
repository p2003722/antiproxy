import Foundation
import Network
import LibXray

/// 应用内私有本地回环隧道管理器（底层由官方 LibXray 核心驱动，支持 VLESS Reality / Vision / VMess / Trojan / SS 全协议）
nonisolated final class LocalProxyServer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.antigravity.remote.xrayrunner", qos: .userInitiated)
    private var activeLocalPort: UInt16?
    private var activeConfig: ProxyConfig?

    enum RunnerError: LocalizedError {
        case invokeFailed(String)
        case noFreePort

        var errorDescription: String? {
            switch self {
            case .invokeFailed(let msg):
                return "隧道核心启动失败：\(msg)"
            case .noFreePort:
                return "无法分配本地回环端口"
            }
        }
    }

    /// 启动或重启内置 Xray 核心，在 127.0.0.1 分配空闲 SOCKS5 端口并返回端口号
    func start(with config: ProxyConfig) async throws -> UInt16 {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { [weak self] in
                guard let self else {
                    continuation.resume(throwing: CancellationError())
                    return
                }
                do {
                    self.stopSync()
                    let port = try Self.allocateFreeLocalPort()
                    let xrayJSON = try Self.buildXrayConfigJSON(for: config, localPort: port)
                    try Self.runXrayCore(configJSON: xrayJSON)
                    self.activeLocalPort = port
                    self.activeConfig = config
                    continuation.resume(returning: port)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func stop() {
        queue.async { [weak self] in
            self?.stopSync()
        }
    }

    private func stopSync() {
        _ = try? Self.invokeLibXray(method: "stopXray", payload: nil)
        activeLocalPort = nil
        activeConfig = nil
    }

    // MARK: - LibXray CGoInvoke JSON 桥接 (API Version 3)

    private static func allocateFreeLocalPort() throws -> UInt16 {
        let respData = try invokeLibXray(method: "getFreePorts", payload: ["count": 1])
        if let dict = try JSONSerialization.jsonObject(with: respData) as? [String: Any],
           let dataObj = dict["data"] as? [String: Any],
           let ports = dataObj["ports"] as? [Int],
           let first = ports.first,
           first > 0 && first <= 65535 {
            return UInt16(first)
        }
        throw RunnerError.noFreePort
    }

    private static func runXrayCore(configJSON: String) throws {
        _ = try invokeLibXray(method: "runXray", payload: ["xrayJson": configJSON])
    }

    @discardableResult
    private static func invokeLibXray(method: String, payload: [String: Any]?) throws -> Data {
        var reqObj: [String: Any] = [
            "apiVersion": 3,
            "method": method
        ]
        if let payload {
            reqObj["payload"] = payload
        }
        let reqData = try JSONSerialization.data(withJSONObject: reqObj)
        guard let reqString = String(data: reqData, encoding: .utf8) else {
            throw RunnerError.invokeFailed("请求编码失败")
        }

        let rawResponse: String = reqString.withCString { cStr in
            let mutableCopy = strdup(cStr)
            defer { free(mutableCopy) }
            guard let resPtr = CGoInvoke(mutableCopy) else {
                return #"{"success":false,"error":"null response from LibXray"}"#
            }
            defer { CGoFree(resPtr) }
            return String(cString: resPtr)
        }

        let respData = Data(rawResponse.utf8)
        if let json = try? JSONSerialization.jsonObject(with: respData) as? [String: Any] {
            let success = json["success"] as? Bool ?? false
            if !success {
                let errMsg = json["error"] as? String ?? "未知核心错误"
                // stopXray 在未运行状态下可能返回提示，忽略 stopXray 的非致命状态错误
                if method != "stopXray" {
                    throw RunnerError.invokeFailed(errMsg)
                }
            }
        }
        return respData
    }

    // MARK: - 生成标准 Xray-core Outbound 与 StreamSettings 配置

    static func buildXrayConfigJSON(for config: ProxyConfig, localPort: UInt16) throws -> String {
        let inbound: [String: Any] = [
            "tag": "socks-in",
            "listen": "127.0.0.1",
            "port": Int(localPort),
            "protocol": "socks",
            "settings": [
                "auth": "noauth",
                "udp": true
            ]
        ]

        let outbound = buildOutboundDictionary(for: config)

        let root: [String: Any] = [
            "log": [
                "loglevel": "none"
            ],
            "inbounds": [inbound],
            "outbounds": [outbound]
        ]

        let jsonData = try JSONSerialization.data(withJSONObject: root)
        guard let jsonString = String(data: jsonData, encoding: .utf8) else {
            throw RunnerError.invokeFailed("JSON 序列化失败")
        }
        return jsonString
    }

    private static func buildOutboundDictionary(for config: ProxyConfig) -> [String: Any] {
        var outbound: [String: Any] = [
            "tag": "proxy"
        ]

        let net = config.network.isEmpty ? "tcp" : config.network.lowercased()
        let isReality = config.security.lowercased() == "reality" || !config.realityPublicKey.isEmpty
        let effectiveSNI = config.sni.isEmpty ? config.host : config.sni
        let fp = config.fingerprint.isEmpty ? "chrome" : config.fingerprint

        switch config.protocolType {
        case .vless:
            outbound["protocol"] = "vless"
            var user: [String: Any] = [
                "id": config.credential,
                "encryption": "none"
            ]
            if !config.flow.isEmpty {
                user["flow"] = config.flow
            }
            outbound["settings"] = [
                "vnext": [[
                    "address": config.host,
                    "port": Int(config.port),
                    "users": [user]
                ]]
            ]
            let sec: String
            if isReality {
                sec = "reality"
            } else if config.security.lowercased() == "none" {
                sec = "none"
            } else {
                sec = !config.sni.isEmpty || config.security.lowercased() == "tls" ? "tls" : "none"
            }
            outbound["streamSettings"] = buildStreamSettings(
                network: net,
                security: sec,
                sni: effectiveSNI,
                fingerprint: fp,
                allowInsecure: config.allowInsecureTLS,
                realityPubKey: config.realityPublicKey,
                realityShortId: config.realityShortId,
                path: config.transportPath,
                hostHeader: config.transportHost
            )

        case .vmess:
            outbound["protocol"] = "vmess"
            outbound["settings"] = [
                "vnext": [[
                    "address": config.host,
                    "port": Int(config.port),
                    "users": [[
                        "id": config.credential,
                        "alterId": 0,
                        "security": config.vmessSecurity.isEmpty ? "auto" : config.vmessSecurity
                    ]]
                ]]
            ]
            let sec = config.security.lowercased() == "tls" ? "tls" : "none"
            outbound["streamSettings"] = buildStreamSettings(
                network: net,
                security: sec,
                sni: effectiveSNI,
                fingerprint: fp,
                allowInsecure: config.allowInsecureTLS,
                realityPubKey: "",
                realityShortId: "",
                path: config.transportPath,
                hostHeader: config.transportHost
            )

        case .trojan:
            outbound["protocol"] = "trojan"
            outbound["settings"] = [
                "servers": [[
                    "address": config.host,
                    "port": Int(config.port),
                    "password": config.credential
                ]]
            ]
            let sec = isReality ? "reality" : "tls"
            outbound["streamSettings"] = buildStreamSettings(
                network: net,
                security: sec,
                sni: effectiveSNI,
                fingerprint: fp,
                allowInsecure: config.allowInsecureTLS,
                realityPubKey: config.realityPublicKey,
                realityShortId: config.realityShortId,
                path: config.transportPath,
                hostHeader: config.transportHost
            )

        case .shadowsocks:
            outbound["protocol"] = "shadowsocks"
            outbound["settings"] = [
                "servers": [[
                    "address": config.host,
                    "port": Int(config.port),
                    "method": config.ssCipher.rawValue,
                    "password": config.credential,
                    "uot": true
                ]]
            ]

        default:
            outbound["protocol"] = "freedom"
        }

        return outbound
    }

    private static func buildStreamSettings(
        network: String,
        security: String,
        sni: String,
        fingerprint: String,
        allowInsecure: Bool,
        realityPubKey: String,
        realityShortId: String,
        path: String,
        hostHeader: String
    ) -> [String: Any] {
        var stream: [String: Any] = [
            "network": network,
            "security": security
        ]

        if security == "reality" {
            stream["realitySettings"] = [
                "serverName": sni,
                "fingerprint": fingerprint,
                "publicKey": realityPubKey,
                "shortId": realityShortId,
                "spiderX": ""
            ]
        } else if security == "tls" {
            stream["tlsSettings"] = [
                "serverName": sni,
                "allowInsecure": allowInsecure,
                "fingerprint": fingerprint
            ]
        }

        if network == "ws" {
            var ws: [String: Any] = [
                "path": path.isEmpty ? "/" : path
            ]
            if !hostHeader.isEmpty {
                ws["headers"] = ["Host": hostHeader]
            }
            stream["wsSettings"] = ws
        } else if network == "grpc" {
            stream["grpcSettings"] = [
                "serviceName": path
            ]
        } else if network == "httpupgrade" {
            var hu: [String: Any] = [
                "path": path.isEmpty ? "/" : path
            ]
            if !hostHeader.isEmpty {
                hu["host"] = hostHeader
            }
            stream["httpupgradeSettings"] = hu
        }

        return stream
    }

    /// 构建仅含单条 Outbound 的最小测速配置（供 LibXray pingBatch 内存并发真连接测速使用）
    static func buildPingOnlyJSON(for config: ProxyConfig) throws -> String {
        let outbound = buildOutboundDictionary(for: config)
        let root: [String: Any] = [
            "log": ["loglevel": "none"],
            "outbounds": [outbound]
        ]
        let data = try JSONSerialization.data(withJSONObject: root)
        guard let str = String(data: data, encoding: .utf8) else {
            throw RunnerError.invokeFailed("测速配置序列化失败")
        }
        return str
    }

    /// 批量并发测量各节点访问 Google 的真实 HTTP 代理延迟
    /// 自动处理 LibXray 两个硬限制：(1) 单批最多 5 个配置 (maxPingBatchConfigs=5)；(2) 调用期间不能有活跃 coreServer
    func pingNodesBatch(
        _ configs: [ProxyConfig],
        timeoutSeconds: Int = 5,
        testURL: String = "https://www.gstatic.com/generate_204"
    ) async -> [ProxyConfig: Int] {
        guard !configs.isEmpty else { return [:] }

        let (xrayResults, fallbackTargets) = await withCheckedContinuation { (continuation: CheckedContinuation<([ProxyConfig: Int], [ProxyConfig]), Never>) in
            queue.async { [weak self] in
                var resultsMap: [ProxyConfig: Int] = [:]
                var xrayTargets: [ProxyConfig] = []
                var xrayReqItems: [[String: Any]] = []
                var fallbacks: [ProxyConfig] = []

                for cfg in configs where cfg.protocolType != .direct && cfg.isConfigured {
                    if cfg.protocolType.requiresLocalTunnel,
                       let xrayJson = try? Self.buildPingOnlyJSON(for: cfg) {
                        xrayTargets.append(cfg)
                        xrayReqItems.append([
                            "xrayJson": xrayJson,
                            "outboundTag": "proxy"
                        ])
                    } else {
                        fallbacks.append(cfg)
                    }
                }

                guard !xrayReqItems.isEmpty else {
                    continuation.resume(returning: (resultsMap, fallbacks))
                    return
                }

                // 暂存当前运行中的实例参数，测速期间释放 coreServer 锁，测完立即在原端口无感恢复
                let prevConfig = self?.activeConfig
                let prevPort = self?.activeLocalPort
                if prevConfig != nil {
                    _ = try? Self.invokeLibXray(method: "stopXray", payload: nil)
                }

                // 按每批最多 5 条分片执行 pingBatch
                let chunkSize = 5
                var startIndex = 0
                while startIndex < xrayReqItems.count {
                    let endIndex = min(startIndex + chunkSize, xrayReqItems.count)
                    let chunkItems = Array(xrayReqItems[startIndex..<endIndex])
                    let payload: [String: Any] = [
                        "configs": chunkItems,
                        "timeout": timeoutSeconds,
                        "url": testURL
                    ]
                    if let respData = try? Self.invokeLibXray(method: "pingBatch", payload: payload),
                       let root = try? JSONSerialization.jsonObject(with: respData) as? [String: Any],
                       let dataObj = root["data"] as? [String: Any],
                       let itemResults = dataObj["results"] as? [[String: Any]] {
                        for (offset, item) in itemResults.enumerated() where (startIndex + offset) < xrayTargets.count {
                            let ok = item["success"] as? Bool ?? false
                            let delayVal: Int?
                            if let dInt = item["delay"] as? Int {
                                delayVal = dInt
                            } else if let dInt64 = item["delay"] as? Int64 {
                                delayVal = Int(dInt64)
                            } else if let dNum = item["delay"] as? NSNumber {
                                delayVal = dNum.intValue
                            } else {
                                delayVal = nil
                            }
                            if ok, let ms = delayVal, ms >= 0 {
                                resultsMap[xrayTargets[startIndex + offset]] = max(1, ms)
                            }
                        }
                    }
                    startIndex = endIndex
                }

                if let prevConfig, let prevPort,
                   let restoreJSON = try? Self.buildXrayConfigJSON(for: prevConfig, localPort: prevPort) {
                    _ = try? Self.runXrayCore(configJSON: restoreJSON)
                }

                continuation.resume(returning: (resultsMap, fallbacks))
            }
        }

        var finalMap = xrayResults
        for cfg in fallbackTargets {
            if let ms = await Self.measureLatency(host: cfg.host, port: cfg.port) {
                finalMap[cfg] = ms
            }
        }
        return finalMap
    }

    /// 直接通过已建立的本地/远程 ProxyConfiguration 发送真实 HTTP HEAD 请求测量端到端延迟（不与运行中的 Xray 实例冲突）
    static func probeActiveProxy(_ proxyConfiguration: ProxyConfiguration, timeout: TimeInterval = 6.0) async -> Int? {
        guard let url = URL(string: "https://www.gstatic.com/generate_204") else { return nil }

        for attempt in 0..<2 {
            if attempt > 0 {
                try? await Task.sleep(for: .milliseconds(200))
            }
            let sessionCfg = URLSessionConfiguration.ephemeral
            sessionCfg.proxyConfigurations = [proxyConfiguration]
            sessionCfg.timeoutIntervalForRequest = timeout
            sessionCfg.timeoutIntervalForResource = timeout
            sessionCfg.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            let session = URLSession(configuration: sessionCfg)

            var req = URLRequest(url: url, timeoutInterval: timeout)
            req.httpMethod = "HEAD"

            let start = ContinuousClock.now
            do {
                let (_, resp) = try await session.data(for: req)
                session.invalidateAndCancel()
                if let http = resp as? HTTPURLResponse, (200...399).contains(http.statusCode) {
                    let elapsed = ContinuousClock.now - start
                    let ms = Int(elapsed.components.seconds * 1000) + Int(elapsed.components.attoseconds / 1_000_000_000_000_000)
                    return max(1, ms)
                }
            } catch {
                session.invalidateAndCancel()
            }
        }
        return nil
    }

    /// 根据真实测速结果对节点列表智能择优排序（可用非香港节点按延迟升序排最前，不可达置底）
    static func rankNodesByLatency(_ nodes: [ProxyConfig], latencies: [ProxyConfig: Int]) -> [ProxyConfig] {
        let indexed = Array(nodes.enumerated())
        return indexed.sorted { lhs, rhs in
            let a = lhs.element
            let b = rhs.element
            let latA = latencies[a]
            let latB = latencies[b]

            // 1. 可达节点永远优先于超时不可达节点
            let aAlive = latA != nil
            let bAlive = latB != nil
            if aAlive != bAlive { return aAlive }

            // 2. 同为可达节点时，非香港节点优先于香港受限节点
            if aAlive && bAlive {
                let aHK = ProxyURLParser.isLikelyHongKongNode(a.name)
                let bHK = ProxyURLParser.isLikelyHongKongNode(b.name)
                if aHK != bHK { return !aHK }
                if let msA = latA, let msB = latB, msA != msB {
                    return msA < msB
                }
            }

            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    /// 测量远端节点握手或真实代理延迟（毫秒）
    static func measureLatency(host: String, port: UInt16) async -> Int? {
        guard !host.isEmpty, let nwPort = NWEndpoint.Port(rawValue: port) else { return nil }
        let conn = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
        let measureQueue = DispatchQueue(label: "com.antigravity.remote.ping")
        let startTime = ContinuousClock.now

        return await withCheckedContinuation { continuation in
            final class OnceGate: @unchecked Sendable {
                var done = false
            }
            let gate = OnceGate()

            measureQueue.asyncAfter(deadline: .now() + 4.0) {
                guard !gate.done else { return }
                gate.done = true
                conn.cancel()
                continuation.resume(returning: nil)
            }

            conn.stateUpdateHandler = { state in
                guard !gate.done else { return }
                switch state {
                case .ready:
                    gate.done = true
                    let elapsed = ContinuousClock.now - startTime
                    let ms = Int(elapsed.components.seconds * 1000) + Int(elapsed.components.attoseconds / 1_000_000_000_000_000)
                    conn.cancel()
                    continuation.resume(returning: max(1, ms))
                case .failed, .cancelled:
                    gate.done = true
                    conn.cancel()
                    continuation.resume(returning: nil)
                default:
                    break
                }
            }
            conn.start(queue: measureQueue)
        }
    }
}
