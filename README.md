# HoverDrop

跨平台极速局域网与 5GHz 热点文件互传工具（Flutter **Windows + Android**），无需外网与第三方服务器，开箱即用、打开双端自动发现并直传任意类型文件。

## 核心特性

### 1. 极限网络 I/O 与底层调优
- **1 MB 大块双缓冲异步落盘**：发送端通过 `RandomAccessFile` 按 1 MB 分块顺序流式读取；接收端使用 `BytesBuilder(copy: false)` 聚合并以异步双缓冲流水线写盘，网络收包与磁盘写入并行，同时移除多余 `fsync` 阻塞，大幅降低系统调用开销。
- **TCP_NODELAY 与定长裸流直传**：`HttpServer` 与 `HttpClient` 底层 `Socket` 均启用 `SocketOption.tcpNoDelay = true` 禁用 Nagle 算法；显式指定 `Content-Length` 与 `bufferOutput = false`，彻底绕过 `Transfer-Encoding: chunked` 与 multipart 封装开销。
- **100ms UI 刷新节流**：使用单调 `Stopwatch` 节流控制主线程重绘频率（每 100ms 最多一次），避免 UI 渲染抢占 I/O 线程。
- **智能并发调度**：`≤ 50 MB` 小文件采用 3 并发异步队列消除频繁 TCP 握手耗时；`> 50 MB` 大文件独占通道全速发送。
- **Android 原生性能与多播锁**：传输期间通过 `MethodChannel` 自动持有 `WifiManager.WIFI_MODE_FULL_HIGH_PERF` 与 `PowerManager.PARTIAL_WAKE_LOCK` 防止锁屏降频；前台期间自动持有 `MulticastLock` 保障 `.255` 广播不被网卡硬件丢弃。

### 2. 免配置自动发现与 VPN 防干扰
- **多网卡 `.255` 定向广播 + 单播即时回包**：兼容家用 Wi-Fi 与手机/电脑双向热点，解决单向丢广播问题。
- **TCP `/ping` 子网快速探测兜底**：广播受限时自动并发探测同网段及常见热点网关。
- **VPN 友好隔离**：强制传输客户端 `findProxy = DIRECT` 绕过本地代理，并自动过滤 TUN / Wintun / Clash / Mihomo / WireGuard / VMware / 蜂窝移动网卡及 `198.18.0.0/15` 网段，不向 VPN 隧道发送广播。

### 3. 全格式文件管理、纯文本互传、预览与导出
- **纯文本与剪贴板极速互传**：支持直接输入或一键粘贴剪贴板发送纯文本（`/text`），对端收到后即时弹出复制提醒，并可在「传输任务 → 纯文本」中复制、转发或一键存为 `.txt` 文件。
- 接收任意格式文件并持久化保存在 App 内专属目录 `HoverDropFiles`（按全部、图片、视频、文档、压缩包、其他分类及搜索）。
- **在线预览 / 打开**：图片支持手势缩放预览，文本/代码支持分片阅读与复制，PDF / 视频 / Office 等格式直接调用系统关联程序预览。
- **导出到指定目录**：Windows 弹出原生另存为路径框，Android 通过系统 SAF (`ACTION_CREATE_DOCUMENT`) 自由选择目标目录并 1MB 流式导出。
- **双向真实测速**：内置 16 MB 内存双向吞吐测速（`/speedtest`）与 5 次 Ping 平均延迟/丢包率检测。

## 快速构建

```bash
flutter pub get
flutter analyze

# Windows Release
flutter build windows --release

# Android Release
flutter build apk --release
```

## 使用建议
1. **优先使用 5GHz 频段**：手机或电脑开启个人热点时尽量切换为 **5GHz** 频段（避免 2.4GHz 物理限速在 5~8 MB/s）。
2. **Windows 防火墙**：首次运行请同时允许访问 **专用网络** 与 **公用网络**。
3. **VPN 共存**：如手机端或电脑端开启 TUN 全局模式，请在 VPN 客户端开启 **绕过局域网（Bypass LAN）** 或在分应用代理中排除 HoverDrop。
