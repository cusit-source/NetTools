import SwiftUI

@main
struct NetToolsApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

struct ContentView: View {
    var body: some View {
        TabView {
            NetworkInfoView()
                .tabItem { Label("本机网络", systemImage: "network") }
            PingView()
                .tabItem { Label("Ping 测试", systemImage: "waveform.path.ecg") }
            DNSView()
                .tabItem { Label("DNS 解析", systemImage: "magnifyingglass") }
        }
    }
}
