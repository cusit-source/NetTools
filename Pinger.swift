import Foundation
import Network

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

/// 基于 Network 框架 NWProtocolPing 的 ICMP Ping 实现，支持 IPv4 / IPv6。
/// 通过传入 IP 字面量（而非域名）来强制协议版本。
final class Pinger: ObservableObject {
    @Published var rows: [PingRow] = []
    @Published var summary: PingSummary?
    @Published var isRunning = false

    private var connection: NWConnection?
    private let queue = DispatchQueue(label: "com.nettools.pinger")
    private var sequence: UInt16 = 0
    private var sentCount = 0
    private let total: Int
    private let timeout: TimeInterval
    private var rtts: [Double] = []

    init(total: Int = 4, timeout: TimeInterval = 2.0) {
        self.total = total
        self.timeout = timeout
    }

    /// 开始对指定主机（IP 字面量或域名）执行 Ping。
    func start(host: String) {
        guard !isRunning else { return }
        DispatchQueue.main.async {
            self.isRunning = true
            self.rows = []
            self.summary = nil
            self.rtts = []
        }
        sentCount = 0
        sequence = 0

        let params = NWParameters()
        let ping = NWProtocolPing.Options()
        params.defaultProtocolStack.transportProtocol = ping
        let conn = NWConnection(host: NWEndpoint.Host(host),
                                port: NWEndpoint.Port(integerLiteral: 0),
                                using: params)
        self.connection = conn

        conn.stateUpdateHandler = { [weak self] state in
            guard let self = self else { return }
            switch state {
            case .ready:
                self.sendNextPing()
            case .failed:
                self.finish()
            case .cancelled:
                break
            default:
                break
            }
        }
        conn.start(queue: queue)
    }

    private func sendNextPing() {
        guard sentCount < total else { finish(); return }
        guard let conn = connection else { finish(); return }

        sequence &+= 1
        sentCount += 1
        let seq = Int(sequence)
        let sendTime = DispatchTime.now()
        var timedOut = false

        let timeoutWork = DispatchWorkItem { [weak self] in
            timedOut = true
            self?.record(seq: seq, ok: false, rttMs: nil)
            self?.advance()
        }
        queue.asyncAfter(deadline: .now() + timeout, execute: timeoutWork)

        let payload = Data("NetTools-Ping".utf8)
        conn.send(content: payload, completion: .contentProcessed({ [weak self] error in
            guard let self = self else { return }
            if let error = error {
                timeoutWork.cancel()
                self.record(seq: seq, ok: false, rttMs: nil, note: error.localizedDescription)
                self.advance()
                return
            }
            conn.receiveMessage { [weak self] data, _, _, recvError in
                guard let self = self else { return }
                if timedOut { return }
                timeoutWork.cancel()
                if recvError == nil, let _ = data {
                    let ns = Double(DispatchTime.now().uptimeNanoseconds - sendTime.uptimeNanoseconds)
                    let ms = ns / 1_000_000.0
                    self.record(seq: seq, ok: true, rttMs: ms)
                } else {
                    self.record(seq: seq, ok: false, rttMs: nil)
                }
                self.advance()
            }
        }))
    }

    private func record(seq: Int, ok: Bool, rttMs: Double?, note: String? = nil) {
        let text = ok ? String(format: "%.1f ms", rttMs ?? 0) : (note ?? "请求超时")
        DispatchQueue.main.async {
            self.rows.append(PingRow(seq: seq, text: text, ok: ok))
            if ok, let ms = rttMs { self.rtts.append(ms) }
        }
    }

    private func advance() {
        queue.async { [weak self] in
            self?.sendNextPing()
        }
    }

    private func finish() {
        connection?.cancel()
        connection = nil
        let sent = sentCount
        let recv = rtts.count
        let loss = sent > 0 ? (1.0 - Double(recv) / Double(sent)) * 100.0 : 0.0
        let min = rtts.min()
        let max = rtts.max()
        let avg = rtts.isEmpty ? nil : rtts.reduce(0, +) / Double(rtts.count)
        DispatchQueue.main.async {
            self.summary = PingSummary(sent: sent, received: recv,
                                       loss: loss, min: min, avg: avg, max: max)
            self.isRunning = false
        }
    }
}
