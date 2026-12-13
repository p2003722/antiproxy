package main

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"net"
	"os"
	"os/signal"
	"strings"
	"sync"
	"syscall"
	"time"

	libXray "github.com/xtls/libxray"
	"github.com/xtls/libxray/xray"
	_ "golang.org/x/crypto/x509roots/fallback"
)

const maxLineBytes = 16 * 1024 * 1024

var defaultFallbackDNS = []string{
	"223.5.5.5:53",
	"8.8.8.8:53",
	"1.1.1.1:53",
}

var (
	dnsMu      sync.RWMutex
	dnsServers []string
)

type invokeEnvelope struct {
	APIVersion int             `json:"apiVersion"`
	Method     string          `json:"method"`
	Payload    json.RawMessage `json:"payload"`
}

type updateDnsPayload struct {
	Servers []string `json:"servers"`
}

type freePortsPayload struct {
	Count        int   `json:"count"`
	ExcludePorts []int `json:"excludePorts"`
}

type jsonResponse struct {
	Success bool   `json:"success"`
	Data    any    `json:"data"`
	Err     string `json:"error"`
}

func normalizeDNSList(rawList []string) []string {
	seen := make(map[string]struct{}, len(rawList)+len(defaultFallbackDNS))
	out := make([]string, 0, len(rawList)+len(defaultFallbackDNS))

	appendAddr := func(item string) {
		trimmed := strings.TrimSpace(item)
		if trimmed == "" {
			return
		}
		if host, port, err := net.SplitHostPort(trimmed); err == nil && host != "" && port != "" {
			norm := net.JoinHostPort(strings.TrimSpace(host), strings.TrimSpace(port))
			if _, exists := seen[norm]; !exists {
				seen[norm] = struct{}{}
				out = append(out, norm)
			}
			return
		}
		if ip := net.ParseIP(trimmed); ip != nil {
			norm := net.JoinHostPort(ip.String(), "53")
			if _, exists := seen[norm]; !exists {
				seen[norm] = struct{}{}
				out = append(out, norm)
			}
		}
	}

	for _, item := range rawList {
		appendAddr(item)
	}
	for _, fb := range defaultFallbackDNS {
		appendAddr(fb)
	}
	return out
}

func setDNSServers(rawList []string) {
	normalized := normalizeDNSList(rawList)
	dnsMu.Lock()
	dnsServers = normalized
	dnsMu.Unlock()
}

func getDNSServers() []string {
	dnsMu.RLock()
	list := make([]string, len(dnsServers))
	copy(list, dnsServers)
	dnsMu.RUnlock()
	if len(list) == 0 {
		return append([]string(nil), defaultFallbackDNS...)
	}
	return list
}

func installAndroidDNSResolver() {
	rawEnv := os.Getenv("AGY_DNS_SERVERS")
	var initial []string
	for _, part := range strings.FieldsFunc(rawEnv, func(r rune) bool {
		return r == ',' || r == ';' || r == ' ' || r == '\t'
	}) {
		if part != "" {
			initial = append(initial, part)
		}
	}
	setDNSServers(initial)

	net.DefaultResolver = &net.Resolver{
		PreferGo: true,
		Dial: func(ctx context.Context, network, _ string) (net.Conn, error) {
			dialNetwork := "udp"
			if strings.HasPrefix(network, "tcp") {
				dialNetwork = "tcp"
			}
			servers := getDNSServers()
			var lastErr error
			baseDialer := &net.Dialer{Timeout: 2 * time.Second}
			for _, server := range servers {
				subCtx, cancel := context.WithTimeout(ctx, 2*time.Second)
				conn, err := baseDialer.DialContext(subCtx, dialNetwork, server)
				cancel()
				if err == nil {
					return conn, nil
				}
				lastErr = err
			}
			if lastErr == nil {
				lastErr = errors.New("no DNS servers configured")
			}
			return nil, lastErr
		},
	}
}

func encodeResp(data any, err error) string {
	resp := jsonResponse{Data: data}
	if err != nil {
		resp.Success = false
		resp.Err = err.Error()
	} else {
		resp.Success = true
	}
	raw, marshalErr := json.Marshal(resp)
	if marshalErr != nil {
		return `{"success":false,"data":null,"error":"failed to marshal response"}`
	}
	return string(raw)
}

func allocateIPv4LoopbackPorts(count int, excludePorts []int) ([]int, error) {
	if count <= 0 {
		count = 1
	}
	excluded := make(map[int]struct{}, len(excludePorts))
	for _, p := range excludePorts {
		if p < 1 || p > 65535 {
			return nil, fmt.Errorf("excluded port out of range: %d", p)
		}
		excluded[p] = struct{}{}
	}
	if count > 65535-len(excluded) {
		return nil, fmt.Errorf("requested port count exceeds available range: %d", count)
	}

	ports := make([]int, 0, count)
	listeners := make([]net.Listener, 0, count)
	defer func() {
		for _, ln := range listeners {
			_ = ln.Close()
		}
	}()

	for len(ports) < count {
		ln, err := net.Listen("tcp4", "127.0.0.1:0")
		if err != nil {
			return nil, err
		}
		listeners = append(listeners, ln)
		tcpAddr, ok := ln.Addr().(*net.TCPAddr)
		if !ok {
			return nil, errors.New("unexpected listener address type")
		}
		port := tcpAddr.Port
		if _, skip := excluded[port]; !skip {
			excluded[port] = struct{}{}
			ports = append(ports, port)
		}
	}
	return ports, nil
}

func handleLine(line string) string {
	var req invokeEnvelope
	if err := json.Unmarshal([]byte(line), &req); err != nil {
		return encodeResp(nil, err)
	}

	switch req.Method {
	case "updateDns":
		var payload updateDnsPayload
		if len(req.Payload) > 0 {
			if err := json.Unmarshal(req.Payload, &payload); err != nil {
				return encodeResp(nil, err)
			}
		}
		setDNSServers(payload.Servers)
		return encodeResp(struct{}{}, nil)

	case "getFreePorts":
		var payload freePortsPayload
		if len(req.Payload) > 0 {
			if err := json.Unmarshal(req.Payload, &payload); err != nil {
				return encodeResp(nil, err)
			}
		}
		ports, err := allocateIPv4LoopbackPorts(payload.Count, payload.ExcludePorts)
		if err != nil {
			return encodeResp(nil, err)
		}
		return encodeResp(map[string]any{"ports": ports}, nil)

	default:
		resp := libXray.Invoke(line)
		// 保证每条 JSON 响应严格为单行，不含意外换行符
		resp = strings.ReplaceAll(resp, "\r", "")
		resp = strings.ReplaceAll(resp, "\n", "")
		return resp
	}
}

func main() {
	// 严格隔离 JSON 协议通道与标准输出，防止第三方库日志破坏 stdin/stdout 协议帧
	protoOut := os.Stdout
	os.Stdout = os.Stderr
	log.SetOutput(os.Stderr)

	installAndroidDNSResolver()

	sigCh := make(chan os.Signal, 1)
	signal.Notify(sigCh, syscall.SIGINT, syscall.SIGTERM)
	go func() {
		<-sigCh
		_ = xray.StopXray()
		os.Exit(0)
	}()

	var writeMu sync.Mutex
	scanner := bufio.NewScanner(os.Stdin)
	scanner.Buffer(make([]byte, 0, 64*1024), maxLineBytes)

	for scanner.Scan() {
		line := strings.TrimSpace(scanner.Text())
		if line == "" {
			continue
		}
		resp := handleLine(line)
		writeMu.Lock()
		_, err := protoOut.Write(append([]byte(resp), '\n'))
		writeMu.Unlock()
		if err != nil {
			break
		}
	}

	_ = xray.StopXray()
	if err := scanner.Err(); err != nil {
		fmt.Fprintf(os.Stderr, "xray-daemon stdin error: %v\n", err)
	}
}
