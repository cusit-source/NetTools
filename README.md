# iOS 网络工具（NetTools）

一个纯本地的 iOS 网络诊断 App，功能：

- **本机网络**：读取所有网络接口的 IPv4 / IPv6 地址、子网掩码、设备主机名、公网 IPv4/IPv6。
- **Ping 测试**：对 IPv4、IPv6 或域名执行 ICMP Ping，显示逐包 RTT 与丢包率（最小/平均/最大）。
- **DNS 解析**：快速解析 A / AAAA，也可查询 MX / TXT / NS / CNAME / SOA 等记录类型。

技术栈：SwiftUI + Network 框架（NWProtocolPing 做 ICMP）+ Darwin BSD Socket（getifaddrs / getaddrinfo）+ dnssd（DNSServiceQueryRecord）。无任何第三方依赖。

---

## 方案一：GitHub 云编译（推荐，免费，无需 Mac）

原理：代码推到 GitHub，用它的免费苹果云服务器自动编译出安装包，下载后用 AltStore 装到 iPhone。
全程免费，只要你有 iPhone 和一台 Windows 电脑（装 AltStore 用）。

### 第 1 步：注册 GitHub 并建仓库（5 分钟）
1. 打开 github.com 注册账号（免费），登录。
2. 右上角 **+ → New repository**。
   - Repository name 填 `nettools`（或任意名字）
   - 选 **Public**（公开仓库才能免费不限量用苹果云编译；不想公开就用 Private，每月也有免费额度，够用）
   - **不要勾选** "Add a README file"（我们自己有 README）
   - 点 **Create repository**

### 第 2 步：上传代码（5 分钟）
1. 进入刚建的仓库 → 点 **Add file → Upload files**。
2. 把这个文件夹里的 **9 个 .swift 文件 + project.yml + README.md**（共 11 个文件）**全部拖进去**。
3. 点 **Commit changes**，直接点 Commit（不用写说明）。

### 第 3 步：添加编译配置（2 分钟）
1. 点 **Add file → Create new file**。
2. 文件名一栏**完整输入**：`.github/workflows/build.yml`
3. 把 `build.yml` 的内容**整个粘贴**进去（本仓库 `.github/workflows/` 目录里有，内容如下）。
4. 点 **Commit changes**。

> build.yml 就是本仓库 `.github/workflows/build.yml`，云端自动编译 + 打包 IPA + 上传，无需改动。

### 第 4 步：触发编译（2 分钟）
1. 仓库顶部切到 **Actions** 标签。
2. 左侧点 **构建 iOS 安装包**，右侧点 **Run workflow**（分支选 main）→ 绿色 **Run workflow**。
3. 等 8~15 分钟，出现绿色 ✓ 表示成功。
4. 点进这次运行记录 → 页面底部 **Artifacts** → 下载 **NetTools-unsigned-ipa**，解压得到 `NetTools.ipa`。

### 第 5 步：AltStore 装到 iPhone（免费签名，7 天自动续期）
1. Windows 电脑下载 **AltServer**：altstore.io → 安装并运行（需要 iTunes/iCloud for Windows，装 AltStore 时按提示装）。
2. iPhone 和电脑连**同一个 WiFi**，数据线连接电脑。
3. 电脑右下角 AltServer 图标 → **Install AltStore** → 选你的 iPhone → 输入 Apple ID 和密码（你的 iCloud 账号，免费）。
4. iPhone 上会出现 AltStore App。首次打开：**设置 → 通用 → VPN与设备管理 → 信任**你的开发者证书。
5. AltStore 里登录同一个 Apple ID（点 Settings 里的 Sign in）。
6. 把第 4 步下载的 `NetTools.ipa` 传到 iPhone（微信/隔空投送都行），用 **AltStore 打开** → 点 **Install**。
7. 装完桌面出现「网络工具」。之后只要 iPhone 和开着 AltServer 的电脑在同一网络，AltStore 会**每 7 天自动续期**，不会掉。

> 免费个人签名最多同时装 3 个自签名 App，NetTools 占 1 个，够用。

---

## 方案二：有 Mac 直接本地编译（备选）

1. 装 Xcode（App Store 免费），用你的 Apple ID 登录（免费个人账号即可，不用开 $99）。
2. 终端进入项目目录，执行：
   ```
   brew install xcodegen
   xcodegen generate
   open NetTools.xcodeproj
   ```
3. Xcode 里选中项目 → Signing & Capabilities → Team 选你的 Apple ID。
4. iPhone 数据线连 Mac，选设备点 ▶ Run。首次在 iPhone 上「设置 → 通用 → VPN与设备管理 → 信任」。
5. 同样 7 天过期，用 AltStore 自动续期。

---

## 已知限制
- 公网 IPv6 只有运营商分配了 IPv6 公网时才查得到，否则显示「获取失败」。
- DNS 记录若包含名称压缩指针（部分 NS/SOA/CNAME），会显示「(压缩/无法解析)」或十六进制，属正常局限。
- 仅用于个人网络诊断，未做上架合规处理；要上架 App Store 需 $99 账号并过审核。

---

## 文件清单
```
NetToolsApp.swift                 # @main 入口 + TabView（本机网络 / Ping / DNS）
NetInterface.swift                # 接口数据模型
NetworkInfoProvider.swift         # getifaddrs 读本机地址 / 公网 IP
Pinger.swift                      # NWProtocolPing 实现 ICMP
DNSResolver.swift                 # getaddrinfo + DNSServiceQueryRecord
NetworkInfoView.swift             # 本机网络页
PingView.swift                    # Ping 测试页
DNSView.swift                     # DNS 解析页
project.yml                       # xcodegen 工程描述（云端/本地生成工程用）
.github/workflows/build.yml       # GitHub Actions 云端编译配置
README.md                         # 本说明
```

> 编译若报错，把云端日志或 Xcode 的红色报错贴给我，我来改。
