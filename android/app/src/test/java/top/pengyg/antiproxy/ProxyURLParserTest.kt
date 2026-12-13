package top.pengyg.antiproxy

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import top.pengyg.antiproxy.core.XrayCore
import top.pengyg.antiproxy.model.ProxyConfig
import top.pengyg.antiproxy.model.ProxyProtocolType
import top.pengyg.antiproxy.parser.ProxyURLParser
import java.nio.charset.StandardCharsets
import java.util.Base64

/**
 * 节点分享链接、Clash YAML 解析与 Xray 核心配置生成的本地 JVM 单元测试
 */
class ProxyURLParserTest {

    private fun encodeB64(text: String): String =
        Base64.getEncoder().encodeToString(text.toByteArray(StandardCharsets.UTF_8))

    @Test
    fun parseVlessRealityUri() {
        val uri =
            "vless://11111111-2222-3333-4444-555555555555@us.example.com:443?type=tcp&security=reality&sni=www.apple.com&pbk=pubKey123&sid=ab12&flow=xtls-rprx-vision&fp=chrome#%E7%BE%8E%E5%9B%BD%E8%8A%82%E7%82%B9"
        val cfg = ProxyURLParser.parseSingleURI(uri)
        assertEquals("协议类型应为 VLESS", ProxyProtocolType.VLESS, cfg.protocolType)
        assertEquals("主机地址应匹配", "us.example.com", cfg.host)
        assertEquals("端口应匹配", 443, cfg.port)
        assertEquals("UUID 应匹配", "11111111-2222-3333-4444-555555555555", cfg.credential)
        assertEquals("安全类型应为 reality", "reality", cfg.security)
        assertEquals("Reality 公钥应匹配", "pubKey123", cfg.realityPublicKey)
        assertEquals("Short ID 应匹配", "ab12", cfg.realityShortId)
        assertEquals("流控应匹配", "xtls-rprx-vision", cfg.flow)
        assertEquals("指纹应匹配", "chrome", cfg.fingerprint)
        assertEquals("节点备注应完成中文 URL 解码", "美国节点", cfg.name)
    }

    @Test
    fun parseVmessBase64JsonUri() {
        val jsonStr =
            """{"v":"2","ps":"日本东京","add":"jp.example.com","port":"8443","id":"aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee","net":"ws","tls":"tls","sni":"jp.example.com","host":"jp.example.com","path":"/ws","scy":"auto"}"""
        val cfg = ProxyURLParser.parseSingleURI("vmess://${encodeB64(jsonStr)}")
        assertEquals("协议类型应为 VMess", ProxyProtocolType.VMess, cfg.protocolType)
        assertEquals("备注名应匹配", "日本东京", cfg.name)
        assertEquals("主机地址应匹配", "jp.example.com", cfg.host)
        assertEquals("端口应为 8443", 8443, cfg.port)
        assertEquals("传输协议应为 ws", "ws", cfg.network)
        assertEquals("安全层应为 tls", "tls", cfg.security)
        assertEquals("WebSocket 路径应匹配", "/ws", cfg.transportPath)
    }

    @Test
    fun parseTrojanWsUri() {
        val uri =
            "trojan://secretPass@sg.example.com:443?type=ws&security=tls&sni=cdn.example.com&path=%2Ftrojan&host=cdn.example.com#%E6%96%B0%E5%8A%A0%E5%9D%A1"
        val cfg = ProxyURLParser.parseSingleURI(uri)
        assertEquals("协议类型应为 Trojan", ProxyProtocolType.Trojan, cfg.protocolType)
        assertEquals("密码应匹配", "secretPass", cfg.credential)
        assertEquals("传输协议应为 ws", "ws", cfg.network)
        assertEquals("路径应解出 /trojan", "/trojan", cfg.transportPath)
        assertEquals("备注名应解出新加坡", "新加坡", cfg.name)
    }

    @Test
    fun parseShadowsocksSip002AndFullBase64() {
        val sipUser = encodeB64("aes-256-gcm:myPass123")
        val cfg1 = ProxyURLParser.parseSingleURI("ss://$sipUser@ss1.example.com:8388#SS-JP")
        assertEquals("SIP002 协议应为 Shadowsocks", ProxyProtocolType.Shadowsocks, cfg1.protocolType)
        assertEquals("加密算法应匹配", "aes-256-gcm", cfg1.ssCipher)
        assertEquals("密码应匹配", "myPass123", cfg1.credential)
        assertEquals("主机地址应匹配", "ss1.example.com", cfg1.host)
        assertEquals("端口应为 8388", 8388, cfg1.port)
        assertEquals("备注应匹配", "SS-JP", cfg1.name)

        val fullPayload = encodeB64("chacha20-poly1305:pass2@ss2.example.com:9443")
        val cfg2 = ProxyURLParser.parseSingleURI("ss://$fullPayload#SS-US")
        assertEquals("应将 chacha20-poly1305 规范为 chacha20-ietf-poly1305", "chacha20-ietf-poly1305", cfg2.ssCipher)
        assertEquals("主机地址应匹配", "ss2.example.com", cfg2.host)
        assertEquals("端口应为 9443", 9443, cfg2.port)
    }

    @Test
    fun parseSocks5WithAuthUri() {
        val cfg = ProxyURLParser.parseSingleURI("socks5://alice:bob123@192.168.1.2:10808#HomeSocks")
        assertEquals("协议应为 SOCKS5", ProxyProtocolType.Socks5, cfg.protocolType)
        assertEquals("用户名应匹配", "alice", cfg.username)
        assertEquals("密码应匹配", "bob123", cfg.credential)
        assertEquals("主机应匹配", "192.168.1.2", cfg.host)
        assertEquals("端口应为 10808", 10808, cfg.port)
        assertEquals("备注应匹配", "HomeSocks", cfg.name)
    }

    @Test
    fun parseHttpsProxyUri() {
        val cfg = ProxyURLParser.parseSingleURI("https://user1:pw2@proxy.example.com:8443#US-HTTPS")
        assertEquals("协议应为 HttpsConnect", ProxyProtocolType.HttpsConnect, cfg.protocolType)
        assertEquals("用户名应匹配", "user1", cfg.username)
        assertEquals("密码应匹配", "pw2", cfg.credential)
        assertEquals("主机应匹配", "proxy.example.com", cfg.host)
        assertEquals("端口应为 8443", 8443, cfg.port)
        assertEquals("默认 SNI 应等于主机名", "proxy.example.com", cfg.sni)
    }

    @Test
    fun parseBase64SubscriptionSortedForGemini() {
        val lines = listOf(
            "socks5://1.1.1.1:1080#香港 01",
            "socks5://2.2.2.2:1080#其他节点",
            "socks5://3.3.3.3:1080#美国 01"
        ).joinToString("\n")
        val list = ProxyURLParser.parseMultipleNodes(encodeB64(lines))
        assertEquals("应解析出 3 条节点", 3, list.size)
        assertEquals("推荐区域美国节点应排在最前", "美国 01", list[0].name)
        assertEquals("普通区域节点应居中", "其他节点", list[1].name)
        assertEquals("香港节点应自动置底", "香港 01", list[2].name)
    }

    @Test
    fun parseClashYamlBlockAndInlineMixed() {
        val yaml = """
            proxies:
              - name: "香港测试"
                type: trojan
                server: hk.example.com
                port: 443
                password: pw1
              - name: "美国Reality"
                type: vless
                server: us.example.com
                port: 443
                uuid: 11111111-2222-3333-4444-555555555555
                tls: true
                flow: xtls-rprx-vision
                reality-opts:
                  public-key: pkValue
                  short-id: sidValue
              - { name: "日本流式", type: vless, server: jp.example.com, port: 443, uuid: 22222222-2222-3333-4444-555555555555, tls: true, reality-opts: { public-key: pk2, short-id: sid2 } }
        """.trimIndent()

        val nodes = ProxyURLParser.parseMultipleNodes(yaml)
        assertEquals("应解析出 3 个 Clash YAML 节点", 3, nodes.size)
        assertEquals("美国 Reality 节点应居首", "美国Reality", nodes[0].name)
        assertEquals("Reality 公钥应解析", "pkValue", nodes[0].realityPublicKey)
        assertEquals("Short ID 应解析", "sidValue", nodes[0].realityShortId)
        assertEquals("日本流式节点应解析", "日本流式", nodes[1].name)
        assertEquals("流式节点内嵌 reality 公钥应解析", "pk2", nodes[1].realityPublicKey)
        assertEquals("香港节点应置底", "香港测试", nodes[2].name)
    }

    @Test
    fun rejectInvalidBase64Bytes() {
        assertNull("非法长度 Base64 应返回 null", ProxyURLParser.decodeBase64Flexible("a"))
        val badUtf8 = Base64.getEncoder().encodeToString(byteArrayOf(0xFF.toByte(), 0xFE.toByte()))
        assertNull("非法 UTF-8 字节应被严格拒绝", ProxyURLParser.decodeBase64Flexible(badUtf8))
    }

    @Test
    fun buildXrayHttpInboundConfigJson() {
        val httpsCfg = ProxyConfig(
            protocolType = ProxyProtocolType.HttpsConnect,
            host = "proxy.example.com",
            port = 8443,
            username = "u1",
            credential = "p1"
        )
        val root1 = JSONObject(XrayCore.buildXrayConfigJSON(httpsCfg, 18080))
        val in1 = root1.getJSONArray("inbounds").getJSONObject(0)
        val out1 = root1.getJSONArray("outbounds").getJSONObject(0)
        assertEquals("入站应统一监听 HTTP", "http", in1.getString("protocol"))
        assertEquals("入站监听地址应严格绑定 127.0.0.1", "127.0.0.1", in1.getString("listen"))
        assertEquals("入站端口应匹配", 18080, in1.getInt("port"))
        assertEquals("HTTPS 出站协议应为 http", "http", out1.getString("protocol"))

        val socksCfg = ProxyConfig(
            protocolType = ProxyProtocolType.Socks5,
            host = "10.0.0.2",
            port = 1080
        )
        val root2 = JSONObject(XrayCore.buildXrayConfigJSON(socksCfg, 18081))
        val out2 = root2.getJSONArray("outbounds").getJSONObject(0)
        assertEquals("SOCKS5 出站协议应为 socks", "socks", out2.getString("protocol"))
    }

    @Test
    fun parseClashYamlUnicodeEscapedEmojiName() {
        val yaml = """
            proxies:
              - name: "[杭州中转] \U0001F1EF\U0001F1F5 日本 01"
                type: vless
                server: jp.example.com
                port: 443
                uuid: 11111111-2222-3333-4444-555555555555
                tls: true
                reality-opts:
                  public-key: pkValue
              - { name: "\U0001F1FA\U0001F1F8 美国 01", type: vless, server: us.example.com, port: 443, uuid: 22222222-2222-3333-4444-555555555555, tls: true, reality-opts: { public-key: pk2 } }
        """.trimIndent()

        val nodes = ProxyURLParser.parseMultipleNodes(yaml)
        assertEquals("应解析出 2 个含 Emoji 转义的 Clash 节点", 2, nodes.size)
        assertEquals("日本节点应正确解码 8 位 Unicode 国旗与中括号", "[杭州中转] \uD83C\uDDEF\uD83C\uDDF5 日本 01", nodes[0].name)
        assertEquals("美国内联节点应还原国旗 Emoji", "\uD83C\uDDFA\uD83C\uDDF8 美国 01", nodes[1].name)
    }

    @Test
    fun decodeAllNodeNameEscapeFormatsAndEmojiSorting() {
        val vlessUri =
            "vless://11111111-2222-3333-4444-555555555555@jp.example.com:443?type=tcp&security=tls#%5CU0001F1EF%5CU0001F1F5%20%E6%97%A5%E6%9C%AC%2002"
        val vlessNode = ProxyURLParser.parseSingleURI(vlessUri)
        assertEquals("VLESS URL 备注应解码 \\U 国旗", "\uD83C\uDDEF\uD83C\uDDF5 日本 02", vlessNode.name)

        val vmessJson =
            """{"v":"2","ps":"\\uD83C\\uDDF8\\uD83C\\uDDEC 新加坡 \\u{1F1F8}\\u{1F1EC}","add":"sg.example.com","port":"443","id":"aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"}"""
        val vmessNode = ProxyURLParser.parseSingleURI("vmess://${encodeB64(vmessJson)}")
        assertEquals("VMess ps 应同时解码代理对与花括号转义", "\uD83C\uDDF8\uD83C\uDDEC 新加坡 \uD83C\uDDF8\uD83C\uDDEC", vmessNode.name)

        val mixedSub = listOf(
            "socks5://1.1.1.1:1080#" + "&#127469;&#127472; 01",
            "socks5://2.2.2.2:1080#普通节点",
            "socks5://3.3.3.3:1080#" + "\\\\U0001F1FA\\\\U0001F1F8 01"
        ).joinToString("\n")
        val sorted = ProxyURLParser.parseMultipleNodes(mixedSub)
        assertEquals("应解析出 3 个纯旗帜 Emoji 节点", 3, sorted.size)
        assertEquals("美国国旗节点应凭借 Emoji 识别排首位", "\uD83C\uDDFA\uD83C\uDDF8 01", sorted[0].name)
        assertEquals("普通节点应居中", "普通节点", sorted[1].name)
        assertEquals("香港实体国旗节点应识别并置底", "\uD83C\uDDED\uD83C\uDDF0 01", sorted[2].name)
    }
}
