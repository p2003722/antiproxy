import { describe, it, expect } from '@ohos/hypium';
import { ProxyURLParser } from '../main/ets/parser/ProxyURLParser';
import { createDefaultProxyConfig, ProxyConfig, ProxyProtocolType } from '../main/ets/model/ProxyConfig';
import { XrayCore } from '../main/ets/core/XrayCore';

interface XrayInboundCheck {
  protocol: string;
  listen: string;
  port: number;
}

interface XrayServerCheck {
  address: string;
  port: number;
}

interface XrayOutboundSettingsCheck {
  servers?: XrayServerCheck[];
}

interface XrayOutboundCheck {
  protocol: string;
  settings?: XrayOutboundSettingsCheck;
}

interface XrayRootCheck {
  inbounds: XrayInboundCheck[];
  outbounds: XrayOutboundCheck[];
}

function encodeBase64Utf8(text: string): string {
  const utf8Bytes: number[] = [];
  for (let i = 0; i < text.length; i++) {
    let code = text.charCodeAt(i);
    if (code < 0x80) {
      utf8Bytes.push(code);
    } else if (code < 0x800) {
      utf8Bytes.push(0xc0 | (code >> 6), 0x80 | (code & 0x3f));
    } else if (code >= 0xd800 && code <= 0xdbff && i + 1 < text.length) {
      const next = text.charCodeAt(i + 1);
      if (next >= 0xdc00 && next <= 0xdfff) {
        const cp = 0x10000 + ((code - 0xd800) << 10) + (next - 0xdc00);
        utf8Bytes.push(
          0xf0 | (cp >> 18),
          0x80 | ((cp >> 12) & 0x3f),
          0x80 | ((cp >> 6) & 0x3f),
          0x80 | (cp & 0x3f)
        );
        i++;
      }
    } else {
      utf8Bytes.push(0xe0 | (code >> 12), 0x80 | ((code >> 6) & 0x3f), 0x80 | (code & 0x3f));
    }
  }
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  let out = '';
  for (let i = 0; i < utf8Bytes.length; i += 3) {
    const b0 = utf8Bytes[i];
    const has1 = i + 1 < utf8Bytes.length;
    const has2 = i + 2 < utf8Bytes.length;
    const b1 = has1 ? utf8Bytes[i + 1] : 0;
    const b2 = has2 ? utf8Bytes[i + 2] : 0;
    out += alphabet.charAt(b0 >> 2);
    out += alphabet.charAt(((b0 & 0x03) << 4) | (b1 >> 4));
    out += has1 ? alphabet.charAt(((b1 & 0x0f) << 2) | (b2 >> 6)) : '=';
    out += has2 ? alphabet.charAt(b2 & 0x3f) : '=';
  }
  return out;
}

export default function proxyURLParserTest() {
  describe('ProxyURLParser 与 XrayCore 配置生成测试', () => {
    it('解析 VLESS Reality 链接', 0, () => {
      const uri = 'vless://11111111-2222-3333-4444-555555555555@us.example.com:443?type=tcp&security=reality&sni=www.apple.com&pbk=pubKey123&sid=ab12&flow=xtls-rprx-vision&fp=chrome#%E7%BE%8E%E5%9B%BD%E8%8A%82%E7%82%B9';
      const cfg = ProxyURLParser.parseSingleURI(uri);
      expect(cfg.protocolType).assertEqual(ProxyProtocolType.VLESS);
      expect(cfg.host).assertEqual('us.example.com');
      expect(cfg.port).assertEqual(443);
      expect(cfg.credential).assertEqual('11111111-2222-3333-4444-555555555555');
      expect(cfg.security).assertEqual('reality');
      expect(cfg.realityPublicKey).assertEqual('pubKey123');
      expect(cfg.realityShortId).assertEqual('ab12');
      expect(cfg.flow).assertEqual('xtls-rprx-vision');
      expect(cfg.fingerprint).assertEqual('chrome');
      expect(cfg.name).assertEqual('美国节点');
    });

    it('解析 VMess Base64 JSON 链接', 0, () => {
      const jsonStr = '{"v":"2","ps":"日本东京","add":"jp.example.com","port":"8443","id":"aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee","net":"ws","tls":"tls","sni":"jp.example.com","host":"jp.example.com","path":"/ws","scy":"auto"}';
      const uri = 'vmess://' + encodeBase64Utf8(jsonStr);
      const cfg = ProxyURLParser.parseSingleURI(uri);
      expect(cfg.protocolType).assertEqual(ProxyProtocolType.VMess);
      expect(cfg.name).assertEqual('日本东京');
      expect(cfg.host).assertEqual('jp.example.com');
      expect(cfg.port).assertEqual(8443);
      expect(cfg.network).assertEqual('ws');
      expect(cfg.security).assertEqual('tls');
      expect(cfg.transportPath).assertEqual('/ws');
    });

    it('解析 Trojan WS 链接', 0, () => {
      const uri = 'trojan://secretPass@sg.example.com:443?type=ws&security=tls&sni=cdn.example.com&path=%2Ftrojan&host=cdn.example.com#%E6%96%B0%E5%8A%A0%E5%9D%A1';
      const cfg = ProxyURLParser.parseSingleURI(uri);
      expect(cfg.protocolType).assertEqual(ProxyProtocolType.Trojan);
      expect(cfg.credential).assertEqual('secretPass');
      expect(cfg.network).assertEqual('ws');
      expect(cfg.transportPath).assertEqual('/trojan');
      expect(cfg.name).assertEqual('新加坡');
    });

    it('解析 Shadowsocks SIP002 与整段 Base64 链接', 0, () => {
      const sipUser = encodeBase64Utf8('aes-256-gcm:myPass123');
      const sipUri = `ss://${sipUser}@ss1.example.com:8388#SS-JP`;
      const cfg1 = ProxyURLParser.parseSingleURI(sipUri);
      expect(cfg1.protocolType).assertEqual(ProxyProtocolType.Shadowsocks);
      expect(cfg1.ssCipher).assertEqual('aes-256-gcm');
      expect(cfg1.credential).assertEqual('myPass123');
      expect(cfg1.host).assertEqual('ss1.example.com');
      expect(cfg1.port).assertEqual(8388);
      expect(cfg1.name).assertEqual('SS-JP');

      const fullPayload = encodeBase64Utf8('chacha20-poly1305:pass2@ss2.example.com:9443');
      const cfg2 = ProxyURLParser.parseSingleURI(`ss://${fullPayload}#SS-US`);
      expect(cfg2.ssCipher).assertEqual('chacha20-ietf-poly1305');
      expect(cfg2.host).assertEqual('ss2.example.com');
      expect(cfg2.port).assertEqual(9443);
    });

    it('解析带鉴权的 SOCKS5 链接', 0, () => {
      const cfg = ProxyURLParser.parseSingleURI('socks5://alice:bob123@192.168.1.2:10808#HomeSocks');
      expect(cfg.protocolType).assertEqual(ProxyProtocolType.Socks5);
      expect(cfg.username).assertEqual('alice');
      expect(cfg.credential).assertEqual('bob123');
      expect(cfg.host).assertEqual('192.168.1.2');
      expect(cfg.port).assertEqual(10808);
      expect(cfg.name).assertEqual('HomeSocks');
    });

    it('解析 Base64 多行订阅并按 Gemini 区域智能排序', 0, () => {
      const lines = [
        'socks5://1.1.1.1:1080#香港 01',
        'socks5://2.2.2.2:1080#其他节点',
        'socks5://3.3.3.3:1080#美国 01'
      ].join('\n');
      const sub = encodeBase64Utf8(lines);
      const list = ProxyURLParser.parseMultipleNodes(sub);
      expect(list.length).assertEqual(3);
      expect(list[0].name).assertEqual('美国 01');
      expect(list[1].name).assertEqual('其他节点');
      expect(list[2].name).assertEqual('香港 01');
    });

    it('解析 Clash YAML 块状与流式混合节点', 0, () => {
      const yaml = [
        'proxies:',
        '  - name: "香港测试"',
        '    type: trojan',
        '    server: hk.example.com',
        '    port: 443',
        '    password: pw1',
        '  - name: "美国Reality"',
        '    type: vless',
        '    server: us.example.com',
        '    port: 443',
        '    uuid: 11111111-2222-3333-4444-555555555555',
        '    tls: true',
        '    flow: xtls-rprx-vision',
        '    reality-opts:',
        '      public-key: pkValue',
        '      short-id: sidValue',
        '  - { name: "日本流式", type: vless, server: jp.example.com, port: 443, uuid: 22222222-2222-3333-4444-555555555555, tls: true, reality-opts: { public-key: pk2, short-id: sid2 } }'
      ].join('\n');

      const nodes = ProxyURLParser.parseMultipleNodes(yaml);
      expect(nodes.length).assertEqual(3);
      // 推荐节点在前，香港置底
      expect(nodes[0].name).assertEqual('美国Reality');
      expect(nodes[0].realityPublicKey).assertEqual('pkValue');
      expect(nodes[0].realityShortId).assertEqual('sidValue');
      expect(nodes[1].name).assertEqual('日本流式');
      expect(nodes[1].realityPublicKey).assertEqual('pk2');
      expect(nodes[2].name).assertEqual('香港测试');
    });

    it('生成 HTTPS 代理与 SOCKS5 的 Xray HTTP 入站配置', 0, () => {
      const httpsCfg: ProxyConfig = createDefaultProxyConfig();
      httpsCfg.protocolType = ProxyProtocolType.HttpsConnect;
      httpsCfg.host = 'proxy.example.com';
      httpsCfg.port = 8443;
      httpsCfg.username = 'u1';
      httpsCfg.credential = 'p1';
      const json1 = XrayCore.buildXrayConfigJSON(httpsCfg, 18080);
      const parsed1 = JSON.parse(json1) as XrayRootCheck;
      expect(parsed1.inbounds[0].protocol).assertEqual('http');
      expect(parsed1.inbounds[0].port).assertEqual(18080);
      expect(parsed1.outbounds[0].protocol).assertEqual('http');

      const socksCfg: ProxyConfig = createDefaultProxyConfig();
      socksCfg.protocolType = ProxyProtocolType.Socks5;
      socksCfg.host = '10.0.0.2';
      socksCfg.port = 1080;
      const json2 = XrayCore.buildXrayConfigJSON(socksCfg, 18081);
      const parsed2 = JSON.parse(json2) as XrayRootCheck;
      expect(parsed2.inbounds[0].protocol).assertEqual('http');
      expect(parsed2.outbounds[0].protocol).assertEqual('socks');
    });

    it('解码 Clash YAML 与分享链接中的各类 Emoji Unicode 转义并按国旗排序', 0, () => {
      const yaml = [
        'proxies:',
        '  - name: "[杭州中转] \\U0001F1EF\\U0001F1F5 日本 01"',
        '    type: vless',
        '    server: jp.example.com',
        '    port: 443',
        '    uuid: 11111111-2222-3333-4444-555555555555',
        '    tls: true',
        '    reality-opts:',
        '      public-key: pkValue',
        '  - { name: "\\\\U0001F1FA\\\\U0001F1F8 美国 01", type: vless, server: us.example.com, port: 443, uuid: 22222222-2222-3333-4444-555555555555, tls: true, reality-opts: { public-key: pk2 } }'
      ].join('\n');

      const clashNodes = ProxyURLParser.parseMultipleNodes(yaml);
      expect(clashNodes.length).assertEqual(2);
      expect(clashNodes[0].name).assertEqual('[杭州中转] \uD83C\uDDEF\uD83C\uDDF5 日本 01');
      expect(clashNodes[1].name).assertEqual('\uD83C\uDDFA\uD83C\uDDF8 美国 01');

      const vlessUri = 'vless://11111111-2222-3333-4444-555555555555@jp2.example.com:443?type=tcp&security=tls#%5CU0001F1EF%5CU0001F1F5%20%E6%97%A5%E6%9C%AC%2002';
      const vlessCfg = ProxyURLParser.parseSingleURI(vlessUri);
      expect(vlessCfg.name).assertEqual('\uD83C\uDDEF\uD83C\uDDF5 日本 02');

      const vmessJson = '{"v":"2","ps":"\\\\uD83C\\\\uDDF8\\\\uD83C\\\\uDDEC 新加坡 \\\\u{1F1F8}\\\\u{1F1EC}","add":"sg.example.com","port":"443","id":"aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"}';
      const vmessCfg = ProxyURLParser.parseSingleURI('vmess://' + encodeBase64Utf8(vmessJson));
      expect(vmessCfg.name).assertEqual('\uD83C\uDDF8\uD83C\uDDEC 新加坡 \uD83C\uDDF8\uD83C\uDDEC');

      const mixedSub = [
        'socks5://1.1.1.1:1080#&#127469;&#127472; 01',
        'socks5://2.2.2.2:1080#普通节点',
        'socks5://3.3.3.3:1080#\\\\U0001F1FA\\\\U0001F1F8 01'
      ].join('\n');
      const sorted = ProxyURLParser.parseMultipleNodes(mixedSub);
      expect(sorted.length).assertEqual(3);
      expect(sorted[0].name).assertEqual('\uD83C\uDDFA\uD83C\uDDF8 01');
      expect(sorted[1].name).assertEqual('普通节点');
      expect(sorted[2].name).assertEqual('\uD83C\uDDED\uD83C\uDDF0 01');
    });
  });
}
