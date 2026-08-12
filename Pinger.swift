import Foundation
import Darwin

struct PingRow: Identifiable {
    let id = UUID()
    let seq: Int
    let text: String
    let ok: Bool
}

struct PingSummary {
    let sent: Int
    let received: Int
    let loss: Double
    let min: Double?
    let avg: Double?
    let max: Double?
}

/// 基于 BSD socket（SOCK_DGRAM + ICMP）的 Ping 实现，支持 IPv4 / IPv6 / 域名。
/// 参考 Apple SimplePing：手动构造 ICMP Echo 报文并计算校验和。
/// 注意：不能用 Network 框架的 NWProtocolPing（未公开 API，新版 SDK 已移除）。
final class Pinger: ObservableObject {
    @Published var rows: [PingRow] = []
    @Published var summary: PingSummary?
    @Published var isRunning = false

    private let queue = DispatchQueue(label: "com.nettools.pinger")
    private let total: Int
    private let timeout: TimeInterval
    private var cancelled = false

    init(total: Int = 4, timeout: TimeInterval = 2.0) {
        self.total = total
        self.timeout = timeout
    }

    func start(host: String) {
        guard !isRunning else { return }
        DispatchQueue.main.async {
            self.isRunning = true
            self.rows = []
            self.summary = nil
        }
        cancelled = false
        queue.async { [weak self] in
            guard let self = self else { return }
            self.runPing(host: host)
        }
    }

    // MARK: - 主流程

    private func runPing(host: String) {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_DGRAM
        var res: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &res) == 0, let first = res else {
            appendText("无法解析主机：\(host)", ok: false)
            finish()
            return
        }
        defer { freeaddrinfo(res) }

        let family = Int32(first.pointee.ai_family)
        let addr = first.pointee.ai_addr!
        let addrLen = socklen_t(first.pointee.ai_addrlen)

        var ipBuf = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        if getnameinfo(addr, addrLen, &ipBuf, socklen_t(ipBuf.count), nil, 0, NI_NUMERICHOST) == 0 {
            appendText("PING \(host) (\(String(cString: ipBuf)))", ok: true)
        }

        // ICMPv6 校验和需要源地址，先 connect（不发送数据）再 getsockname
        var v6Src = in6_addr()
        var v6Dst = in6_addr()
        if family == AF_INET6 {
            let dst6 = addr.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { $0 }
            v6Dst = dst6.pointee.sin6_addr
            let probe = socket(AF_INET6, SOCK_DGRAM, IPPROTO_ICMPV6)
            if probe >= 0 {
                _ = connect(probe, addr, addrLen)
                var local = sockaddr_in6()
                var localLen = socklen_t(MemoryLayout<sockaddr_in6>.size)
                withUnsafeMutablePointer(to: &local) { p in
                    p.withMemoryRebound(to: sockaddr.self, capacity: 1) { sp in
                        getsockname(probe, sp, &localLen)
                    }
                }
                v6Src = local.sin6_addr
                close(probe)
            }
        }

        let sock = socket(family, SOCK_DGRAM, family == AF_INET6 ? IPPROTO_ICMPV6 : IPPROTO_ICMP)
        guard sock >= 0 else {
            appendText("创建 ICMP socket 失败", ok: false)
            finish()
            return
        }
        defer { close(sock) }

        let identifier = UInt16(ProcessInfo.processInfo.processIdentifier & 0xFFFF)
        var sent = 0
        var received = 0
        var rtts: [Double] = []

        for seq in 1...total {
            if cancelled { break }
            let pkt = makePacket(family: family, identifier: identifier, sequence: UInt16(seq), src: v6Src, dst: v6Dst)
            let start = Date()
            let n = pkt.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Int in
                sendto(sock, raw.baseAddress, pkt.count, 0, addr, addrLen)
            }
            if n < 0 {
                appendRow(seq: seq, text: "发送失败", ok: false)
                continue
            }
            sent += 1

            var tv = timeval(tv_sec: Int(timeout), tv_usec: 0)
            setsockopt(sock, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
            var buf = [UInt8](repeating: 0, count: 2048)
            var from = sockaddr_storage()
            var fromLen = socklen_t(MemoryLayout<sockaddr_storage>.size)
            let rn = withUnsafeMutablePointer(to: &from) { fp in
                fp.withMemoryRebound(to: sockaddr.self, capacity: 1) { sp in
                    recvfrom(sock, &buf, buf.count, 0, sp, &fromLen)
                }
            }
            let rtt = Date().timeIntervalSince(start) * 1000
            if rn > 0 {
                received += 1
                rtts.append(rtt)
                appendRow(seq: seq, text: String(format: "时间=%.1fms", rtt), ok: true)
            } else {
                appendRow(seq: seq, text: "请求超时", ok: false)
            }
        }

        let loss = sent > 0 ? Double(sent - received) / Double(sent) * 100 : 0
        let sum = PingSummary(
            sent: sent, received: received, loss: loss,
            min: rtts.min(),
            avg: rtts.isEmpty ? nil : rtts.reduce(0, +) / Double(rtts.count),
            max: rtts.max())
        DispatchQueue.main.async {
            self.summary = sum
            self.isRunning = false
        }
    }

    // MARK: - 报文构造

    private func makePacket(family: Int32, identifier: UInt16, sequence: UInt16, src: in6_addr, dst: in6_addr) -> [UInt8] {
        let payload: [UInt8] = Array("NetTools".utf8)
        var pkt = [UInt8](repeating: 0, count: 8 + payload.count)
        if family == AF_INET6 {
            pkt[0] = 128  // ICMPv6 Echo Request
            pkt[4] = UInt8(identifier >> 8); pkt[5] = UInt8(identifier & 0xFF)
            pkt[6] = UInt8(sequence >> 8); pkt[7] = UInt8(sequence & 0xFF)
            for (i, b) in payload.enumerated() { pkt[8 + i] = b }
            let csum = icmpv6Checksum(src: src, dst: dst, icmpPacket: pkt)
            pkt[2] = UInt8(csum >> 8); pkt[3] = UInt8(csum & 0xFF)
        } else {
            pkt[0] = 8  // ICMPv4 Echo Request
            pkt[4] = UInt8(identifier >> 8); pkt[5] = UInt8(identifier & 0xFF)
            pkt[6] = UInt8(sequence >> 8); pkt[7] = UInt8(sequence & 0xFF)
            for (i, b) in payload.enumerated() { pkt[8 + i] = b }
            let csum = checksum16(pkt)
            pkt[2] = UInt8(csum >> 8); pkt[3] = UInt8(csum & 0xFF)
        }
        return pkt
    }

    private func checksum16(_ data: [UInt8]) -> UInt16 {
        var sum: UInt32 = 0
        var i = 0
        while i + 1 < data.count {
            sum += (UInt32(data[i]) << 8) | UInt32(data[i + 1])
            i += 2
        }
        if i < data.count { sum += UInt32(data[i]) << 8 }
        while sum >> 16 != 0 { sum = (sum & 0xFFFF) + (sum >> 16) }
        return UInt16(~sum & 0xFFFF)
    }

    private func icmpv6Checksum(src: in6_addr, dst: in6_addr, icmpPacket: [UInt8]) -> UInt16 {
        var data: [UInt8] = []
        withUnsafeBytes(of: src) { data.append(contentsOf: Array($0)) }
        withUnsafeBytes(of: dst) { data.append(contentsOf: Array($0)) }
        let len = UInt32(icmpPacket.count)
        data.append(UInt8((len >> 24) & 0xFF)); data.append(UInt8((len >> 16) & 0xFF))
        data.append(UInt8((len >> 8) & 0xFF)); data.append(UInt8(len & 0xFF))
        data.append(0); data.append(0); data.append(0)
        data.append(58)  // ICMPv6 Next Header
        data.append(contentsOf: icmpPacket)
        return checksum16(data)
    }

    // MARK: - UI 辅助

    private func appendRow(seq: Int, text: String, ok: Bool) {
        DispatchQueue.main.async {
            self.rows.append(PingRow(seq: seq, text: text, ok: ok))
        }
    }

    private func appendText(_ text: String, ok: Bool) {
        DispatchQueue.main.async {
            self.rows.append(PingRow(seq: self.rows.count + 1, text: text, ok: ok))
        }
    }

    private func finish() {
        DispatchQueue.main.async {
            if self.rows.isEmpty { self.rows.append(PingRow(seq: 1, text: "无结果", ok: false)) }
            self.isRunning = false
        }
    }
}
