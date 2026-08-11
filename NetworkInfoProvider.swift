import Foundation
import Darwin

/// 读取本机网络接口信息（IPv4 / IPv6 / 掩码），以及设备主机名和公网 IP。
final class NetworkInfoProvider {

    /// 枚举所有网络接口，返回 IPv4 与 IPv6 地址。
    static func localInterfaces() -> [NetInterface] {
        var result: [NetInterface] = []
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return result }
        defer { freeifaddrs(ifaddr) }

        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let interface = ptr {
            let addr = interface.pointee.ifa_addr
            if let addr = addr {
                let family = Int32(addr.pointee.sa_family)
                if family == AF_INET || family == AF_INET6 {
                    let name = String(cString: interface.pointee.ifa_name)

                    var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    if getnameinfo(addr,
                                   socklen_t(addr.pointee.sa_len),
                                   &host,
                                   socklen_t(host.count),
                                   nil, 0,
                                   NI_NUMERICHOST) == 0 {
                        let address = String(cString: host)

                        var maskStr: String? = nil
                        if let nm = interface.pointee.ifa_netmask {
                            var mask = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                            if getnameinfo(nm,
                                          socklen_t(nm.pointee.sa_len),
                                          &mask,
                                          socklen_t(mask.count),
                                          nil, 0,
                                          NI_NUMERICHOST) == 0 {
                                maskStr = String(cString: mask)
                            }
                        }

                        let fam = family == AF_INET ? "IPv4" : "IPv6"
                        result.append(NetInterface(name: name,
                                                   family: fam,
                                                   address: address,
                                                   netmask: maskStr))
                    }
                }
            }
            ptr = interface.pointee.ifa_next
        }
        return result
    }

    /// 设备主机名（来自 gethostname）。
    static func deviceHostname() -> String {
        var buf = [CChar](repeating: 0, count: 256)
        if gethostname(&buf, 256) == 0 {
            return String(cString: buf)
        }
        return ProcessInfo.processInfo.hostName
    }

    /// 获取公网 IP。useIPv6 时用支持 IPv6 的接口（若运营商未分配 IPv6 公网会得到 nil）。
    static func publicIP(useIPv6: Bool, completion: @escaping (String?) -> Void) {
        let urlStr = useIPv6
            ? "https://api64.ipify.org?format=text"
            : "https://api.ipify.org?format=text"
        guard let url = URL(string: urlStr) else { completion(nil); return }

        var req = URLRequest(url: url, timeoutInterval: 8)
        req.setValue("NetTools/1.0", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, _, _ in
            if let data = data,
               let s = String(data: data, encoding: .utf8) {
                completion(s.trimmingCharacters(in: .whitespacesAndNewlines))
            } else {
                completion(nil)
            }
        }.resume()
    }
}
