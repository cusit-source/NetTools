import SwiftUI

struct NetworkInfoView: View {
    @State private var interfaces: [NetInterface] = []
    @State private var hostname: String = ""
    @State private var publicV4: String = "—"
    @State private var publicV6: String = "—"
    @State private var loadingPublic = false

    private var grouped: [String: [NetInterface]] {
        Dictionary(grouping: interfaces, by: { $0.name })
    }

    var body: some View {
        NavigationView {
            List {
                Section("设备") {
                    HStack {
                        Text("主机名")
                        Spacer()
                        Text(hostname).foregroundStyle(.secondary)
                    }
                }

                Section("公网地址") {
                    HStack {
                        Text("IPv4")
                        Spacer()
                        Text(publicV4).foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("IPv6")
                        Spacer()
                        Text(publicV6).foregroundStyle(.secondary)
                    }
                    Button("刷新公网 IP") { loadPublic() }
                        .disabled(loadingPublic)
                }

                ForEach(grouped.keys.sorted(), id: \.self) { ifName in
                    Section(ifName) {
                        ForEach(grouped[ifName] ?? []) { item in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.family)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(item.address)
                                    .font(.system(.body, design: .monospaced))
                                if let nm = item.netmask {
                                    Text("掩码 \(nm)")
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("本机网络")
            .toolbar {
                Button("刷新") { refresh() }
            }
        }
        .onAppear { refresh() }
    }

    private func refresh() {
        interfaces = NetworkInfoProvider.localInterfaces()
        hostname = NetworkInfoProvider.deviceHostname()
        loadPublic()
    }

    private func loadPublic() {
        loadingPublic = true
        publicV4 = "查询中…"
        NetworkInfoProvider.publicIP(useIPv6: false) { v4 in
            DispatchQueue.main.async { self.publicV4 = v4 ?? "获取失败" }
        }
        publicV6 = "查询中…"
        NetworkInfoProvider.publicIP(useIPv6: true) { v6 in
            DispatchQueue.main.async {
                self.publicV6 = v6 ?? "获取失败（可能无 IPv6 公网）"
                self.loadingPublic = false
            }
        }
    }
}
