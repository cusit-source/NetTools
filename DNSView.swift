import SwiftUI

struct DNSView: View {
    @State private var domain = "apple.com"
    @State private var mode = 0              // 0 A/AAAA 快速, 1 指定类型
    @State private var recordType = 0
    @State private var records: [DNSRecord] = []
    @State private var quick: [String] = []
    @State private var loading = false
    @State private var message = ""

    let types: [(name: String, code: UInt16)] = [
        ("A", 1), ("AAAA", 28), ("CNAME", 5), ("NS", 2),
        ("MX", 15), ("TXT", 16), ("SOA", 6)
    ]

    var body: some View {
        NavigationView {
            VStack {
                Form {
                    Section("域名") {
                        TextField("输入域名", text: $domain)
                        Picker("模式", selection: $mode) {
                            Text("A / AAAA 快速").tag(0)
                            Text("指定记录类型").tag(1)
                        }
                        .pickerStyle(.segmented)
                    }

                    if mode == 1 {
                        Section("记录类型") {
                            Picker("类型", selection: $recordType) {
                                ForEach(0..<types.count, id: \.self) { i in
                                    Text(types[i].name).tag(i)
                                }
                            }
                            .pickerStyle(.wheel)
                        }
                    }

                    Section("结果") {
                        if loading { ProgressView() }
                        if mode == 0 {
                            if quick.isEmpty && !loading {
                                Text(message.isEmpty ? "点击“解析”" : message)
                                    .foregroundStyle(.secondary)
                            }
                            ForEach(quick, id: \.self) { ip in
                                Text(ip).font(.system(.body, design: .monospaced))
                            }
                        } else {
                            if records.isEmpty && !loading {
                                Text(message.isEmpty ? "点击“解析”" : message)
                                    .foregroundStyle(.secondary)
                            }
                            ForEach(records) { rec in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(rec.type)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Text(rec.value)
                                        .font(.system(.caption, design: .monospaced))
                                }
                            }
                        }
                    }
                }

                Button(action: resolve) {
                    if loading { ProgressView().frame(maxWidth: .infinity) }
                    else { Text("解析").frame(maxWidth: .infinity) }
                }
                .buttonStyle(.borderedProminent)
                .padding()
                .disabled(loading)
            }
            .navigationTitle("DNS 解析")
        }
    }

    private func resolve() {
        let d = domain.trimmingCharacters(in: .whitespaces)
        guard !d.isEmpty else { return }
        loading = true
        message = ""

        if mode == 0 {
            quick = []
            DispatchQueue.global().async {
                let v4 = DNSResolver.resolve(host: d, family: AF_INET).map { "IPv4  \($0)" }
                let v6 = DNSResolver.resolve(host: d, family: AF_INET6).map { "IPv6  \($0)" }
                let all = v4 + v6
                DispatchQueue.main.async {
                    quick = all
                    loading = false
                    if all.isEmpty { message = "未解析到地址" }
                }
            }
        } else {
            records = []
            let code = types[recordType].code
            DNSResolver.query(name: d, type: code) { recs in
                DispatchQueue.main.async {
                    records = recs
                    loading = false
                    if recs.isEmpty { message = "无记录或查询失败" }
                }
            }
        }
    }
}
