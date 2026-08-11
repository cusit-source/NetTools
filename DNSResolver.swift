import Foundation
import Darwin
import dnssd

struct DNSRecord: Identifiable {
    let id = UUID()
    let type: String
    let value: String
}

/// DNS 解析工具：
/// - resolve(host:family:) 用 getaddrinfo 解析 A / AAAA（最可靠）。
/// - query(name:type:) 用 DNSServiceQueryRecord 查询任意记录类型（MX / TXT / NS / CNAME / SOA 等）。
final class DNSResolver {

    /// 快速解析 IPv4 / IPv6 地址。family 传 nil 则同时返回 v4 和 v6。
    static func resolve(host: String, family: Int32? = nil) -> [String] {
        var hints = addrinfo()
        if let fam = family { hints.ai_family = fam }
        else { hints.ai_family = AF_UNSPEC }
        hints.ai_socktype = SOCK_STREAM

        var res: UnsafeMutablePointer<addrinfo>?
        if getaddrinfo(host, nil, &hints, &res) != 0 { return [] }
        defer { freeaddrinfo(res) }

        var out: [String] = []
        var ptr = res
        while let info = ptr {
            if let addr = info.pointee.ai_addr {
                var buf = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(addr,
                               socklen_t(info.pointee.ai_addrlen),
                               &buf,
                               socklen_t(buf.count),
                               nil, 0,
                               NI_NUMERICHOST) == 0 {
                    let s = String(cString: buf)
                    if !out.contains(s) { out.append(s) }
                }
            }
            ptr = info.pointee.ai_next
        }
        return out
    }

    /// 查询指定类型的 DNS 记录（异步，内部自带超时）。
    static func query(name: String, type: UInt16, completion: @escaping ([DNSRecord]) -> Void) {
        let op = DNSQueryOperation(name: name, type: type)
        op.run(timeout: 5.0, completion: completion)
    }
}

final class DNSQueryOperation {
    let name: String
    let type: UInt16
    var results: [DNSRecord] = []
    var finished = false

    init(name: String, type: UInt16) {
        self.name = name
        self.type = type
    }

    func run(timeout: TimeInterval, completion: @escaping ([DNSRecord]) -> Void) {
        var sdRef: DNSServiceRef?
        let unmanaged = Unmanaged.passRetained(self)

        let reply: DNSServiceQueryRecordReply = { _, _, _, errorCode, _, rrtype, _, rdlen, rdata, _, context in
            guard let context = context else { return }
            let op = Unmanaged<DNSQueryOperation>.fromOpaque(context).takeUnretainedValue()
            guard errorCode == 0, let rdata = rdata else { return }
            op.results.append(op.parse(rrtype: rrtype, rdlen: rdlen, rdata: rdata))
        }

        let status = DNSServiceQueryRecord(&sdRef, 0, 0, name, type,
                                           UInt16(kDNSSClass_IN), reply, unmanaged.toOpaque())
        guard status == kDNSServiceErr_NoError, let ref = sdRef else {
            unmanaged.release()
            completion([])
            return
        }

        DispatchQueue.global(qos: .userInitiated).async {
            let fd = DNSServiceRefSockFD(ref)
            let start = Date()
            var fds = fd_set()
            while !self.finished && Date().timeIntervalSince(start) < timeout {
                fd_zero(&fds)
                if fd >= 0 { fd_set(Int(fd), &fds) }
                var tv = timeval(tv_sec: 0, tv_usec: 100_000)
                let rc = select(Int32(fd) + 1, &fds, nil, nil, &tv)
                if rc > 0 { _ = DNSServiceProcessResult(ref) }
            }
            DNSServiceRefDeallocate(ref)
            self.finished = true
            unmanaged.release()
            completion(self.results)
        }
    }

    // MARK: - rdata 解析（尽力而为，压缩名可能解析不出）

    private func parse(rrtype: UInt16, rdlen: UInt16, rdata: UnsafePointer<CChar>) -> DNSRecord {
        let len = Int(rdlen)
        let raw = UnsafeRawPointer(rdata)
        let typeName: String = {
            switch rrtype {
            case 1:  return "A"
            case 28: return "AAAA"
            case 5:  return "CNAME"
            case 2:  return "NS"
            case 15: return "MX"
            case 16: return "TXT"
            case 6:  return "SOA"
            case 33: return "SRV"
            default: return "TYPE(\(rrtype))"
            }
        }()

        let value: String
        switch rrtype {
        case 1:
            var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            value = inet_ntop(AF_INET, raw, &buf, socklen_t(INET_ADDRSTRLEN)) != nil
                ? String(cString: buf) : hexDump(raw, len)
        case 28:
            var buf = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
            value = inet_ntop(AF_INET6, raw, &buf, socklen_t(INET6_ADDRSTRLEN)) != nil
                ? String(cString: buf) : hexDump(raw, len)
        case 16:
            value = parseTXT(raw, len)
        case 15:
            value = parseMX(raw, len)
        case 5, 2:
            value = parseName(raw, len) ?? hexDump(raw, len)
        case 6:
            value = parseSOA(raw, len)
        default:
            value = hexDump(raw, len)
        }
        return DNSRecord(type: typeName, value: value)
    }

    private func bytes(_ raw: UnsafeRawPointer) -> UnsafePointer<UInt8> {
        raw.assumingMemoryBound(to: UInt8.self)
    }

    private func hexDump(_ raw: UnsafeRawPointer, _ len: Int) -> String {
        let b = bytes(raw)
        guard len > 0 else { return "(空)" }
        var s = ""
        for i in 0..<len { s += String(format: "%02X ", b[i]) }
        return s
    }

    private func parseTXT(_ raw: UnsafeRawPointer, _ len: Int) -> String {
        let b = bytes(raw)
        var out: [String] = []
        var i = 0
        while i < len {
            let slen = Int(b[i]); i += 1
            if i + slen > len { break }
            let data = Data(bytes: b + i, count: slen)
            if let s = String(data: data, encoding: .utf8), !s.isEmpty {
                out.append(s)
            } else {
                var h = ""
                for j in 0..<slen { h += String(format: "%02X ", b[i + j]) }
                out.append(h)
            }
            i += slen
        }
        return out.joined(separator: " | ")
    }

    private func parseMX(_ raw: UnsafeRawPointer, _ len: Int) -> String {
        let b = bytes(raw)
        guard len >= 3 else { return hexDump(raw, len) }
        let pref = (Int(b[0]) << 8) | Int(b[1])
        let name = parseName(from: b, offset: 2, len: len) ?? "(压缩/无法解析)"
        return "优先级 \(pref) -> \(name)"
    }

    private func parseName(_ raw: UnsafeRawPointer, _ len: Int) -> String? {
        parseName(from: bytes(raw), offset: 0, len: len)
    }

    private func parseName(from b: UnsafePointer<UInt8>, offset: Int, len: Int) -> String? {
        var labels: [String] = []
        var i = offset
        while i < len {
            let llen = Int(b[i])
            if llen == 0 { break }
            if (llen & 0xC0) == 0xC0 { return labels.isEmpty ? nil : labels.joined(separator: ".") }
            i += 1
            if i + llen > len { return nil }
            let data = Data(bytes: b + i, count: llen)
            guard let s = String(data: data, encoding: .utf8) else { return nil }
            labels.append(s)
            i += llen
        }
        return labels.joined(separator: ".")
    }

    private func parseSOA(_ raw: UnsafeRawPointer, _ len: Int) -> String {
        let b = bytes(raw)
        guard let mname = parseName(from: b, offset: 0, len: len) else { return hexDump(raw, len) }
        var i = advancePastName(from: b, offset: 0, len: len)
        guard let rname = parseName(from: b, offset: i, len: len) else { return hexDump(raw, len) }
        i = advancePastName(from: b, offset: i, len: len)
        guard i + 20 <= len else { return hexDump(raw, len) }
        let serial = readU32(b, i), refresh = readU32(b, i + 4), retry = readU32(b, i + 8)
        let expire = readU32(b, i + 12), minimum = readU32(b, i + 16)
        return "MNAME=\(mname) RNAME=\(rname) serial=\(serial) refresh=\(refresh) retry=\(retry) expire=\(expire) min=\(minimum)"
    }

    private func advancePastName(from b: UnsafePointer<UInt8>, offset: Int, len: Int) -> Int {
        var i = offset
        while i < len {
            let llen = Int(b[i])
            if llen == 0 { return i + 1 }
            if (llen & 0xC0) == 0xC0 { return i + 2 }
            i += 1 + llen
        }
        return i
    }

    private func readU32(_ b: UnsafePointer<UInt8>, _ i: Int) -> UInt32 {
        (UInt32(b[i]) << 24) | (UInt32(b[i + 1]) << 16) | (UInt32(b[i + 2]) << 8) | UInt32(b[i + 3])
    }
}
