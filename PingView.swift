import SwiftUI
import Darwin

struct PingView: View {
    @State private var target = "www.apple.com"
    @State private var mode = 0          // 0 自动, 1 仅 IPv4, 2 仅 IPv6
    @StateObject private var pinger = Pinger()
    @State private var resolving = false

    var body: some View {
        NavigationView {
            VStack {
                Form {
                    Section("目标") {
                        TextField("域名或 IP", text: $target)
                        Picker("协议", selection: $mode) {
                            Text("自动").tag(0)
                            Text("仅 IPv4").tag(1)
                            Text("仅 IPv6").tag(2)
                        }
                        .pickerStyle(.segmented)
                    }

                    Section {
                        resultsContent
                    } header: {
                        Text("结果")
                    }
                }

                Button(action: startPing) {
                    if pinger.isRunning {
                        ProgressView().frame(maxWidth: .infinity)
                    } else {
                        Text("开始 Ping").frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.borderedProminent)
                .padding()
                .disabled(pinger.isRunning || resolving)
            }
            .navigationTitle("Ping 测试")
        }
    }

    @ViewBuilder
    private var resultsContent: some View {
        emptyHint
        rowsList
        summaryBlock
    }

    @ViewBuilder
    private var emptyHint: some View {
        if pinger.rows.isEmpty && !pinger.isRunning {
            Text("点击“开始 Ping”").foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var rowsList: some View {
        if !pinger.rows.isEmpty {
            Text(pinger.rows.map { row in
                (row.ok ? "✓ " : "✗ ") + "#\(row.seq)  \(row.text)"
            }.joined(separator: "\n"))
            .font(.system(.body, design: .monospaced))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder
    private var summaryBlock: some View {
        if let s = pinger.summary {
            VStack(alignment: .leading, spacing: 4) {
                Text("发送 \(s.sent) · 接收 \(s.received) · 丢包 \(String(format: "%.0f%%", s.loss))")
                if let min = s.min, let avg = s.avg, let max = s.max {
                    Text("最小 \(String(format: "%.1f", min))ms · 平均 \(String(format: "%.1f", avg))ms · 最大 \(String(format: "%.1f", max))ms")
                }
            }
            .font(.caption)
        }
    }

    private func startPing() {
        let raw = target.trimmingCharacters(in: .whitespaces)
        guard !raw.isEmpty else { return }
        resolving = true
        DispatchQueue.global().async {
            var hostToPing = raw
            if mode == 1 {
                if let v4 = DNSResolver.resolve(host: raw, family: AF_INET).first {
                    hostToPing = v4
                }
            } else if mode == 2 {
                if let v6 = DNSResolver.resolve(host: raw, family: AF_INET6).first {
                    hostToPing = v6
                }
            }
            DispatchQueue.main.async { resolving = false }
            self.pinger.start(host: hostToPing)
        }
    }
}
