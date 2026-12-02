# MusicHub

iOS 原生聚合音乐播放器（个人自用）——把网易云、QQ 音乐等平台的音乐装进一个 app，替代手机上的多个官方播放器。

> 架构上采用**低耦合插件化**设计：v1 完整接入网易云，QQ 音乐及更多平台按"拼图"方式逐一插入，数据模型与服务端路由从第一天就为多平台预留了切口。

## 功能（v0.1.0）

- **账号登录态**：网易云 cookie 持久化在服务端 `data/`（服务端已提供二维码登录接口 `/api/netease/login/qr/*`；app 内扫码 UI 尚未实现，当前登录态由服务端接口获取）
- **每日推荐 / 推荐歌单**：登录态个性化内容（黑胶账号权益内）
- **聚合搜索**：统一曲目模型，VIP 角标、灰色曲目置灰
- **播放内核**：AVPlayer 流式播放、锁屏 Now Playing、耳机线控、播放队列与上一首回退、来电/拔耳机中断处理
- **歌单浏览**：云歌单分页加载、播放全部
- **本地收藏夹**：SwiftData 持久化，跨平台数据结构
- **iOS 26 原生设计**：`tabViewBottomAccessory` 迷你播放条与 Liquid Glass 底栏融为一体

## 架构

```
iPhone App（SwiftUI · iOS 26 SDK）
   │  局域网 HTTP · 统一 JSON 契约 · token 鉴权
   ▼
Windows 服务端（Node.js · Express · 端口 8600）
   ├─ /api/netease/*  ← NeteaseProvider（网易云反向接口适配）
   └─ /api/qq/*       ← 预留（v2 插入）
   ▼
各音乐平台
```

**设计决策**：接口层与 UI 完全解耦——平台接口失效只需改服务端，无需重签 app；客户端只见统一契约。

## 无 Mac 的 iOS 开发流水线

本项目全程在 Windows 上开发，通过 GitHub Actions 远程构建：

```
本地编写 Swift/XcodeGen 工程 → push → macOS runner（Xcode 26）
→ XcodeGen 生成工程 → 无签名 xcodebuild → unsigned .ipa
→ Sideloadly / Palone 侧载 → 真机验证 → 反馈迭代
```

CI 配置见 `.github/workflows/build.yml`：push 到 `main` 或推送 `v*` tag 都会产出可侧载的 ipa（artifact 保留 14 天）。

## 技术栈

- **客户端**：Swift / SwiftUI · iOS 26 SDK · AVPlayer + Media Player · SwiftData · XcodeGen
- **服务端**：Node.js · Express · [NeteaseCloudMusicApi](https://github.com/Binaryify/NeteaseCloudMusicApi)（模块化调用）
- **构建**：GitHub Actions（macOS runner）· Sideloadly 侧载

## 本地部署

1. **服务端**（Windows/Mac/Linux 皆可）：
   ```bash
   cd music-server/app && npm install
   npm start          # 监听 8600，启动日志含 token 与局域网地址
   ```
   Windows 上也可直接双击工作区的 `启动音乐服务端.bat`。
2. **App**：下载 Releases 中的 ipa，用 [Sideloadly](https://sideloadly.io) 或 AltStore 侧载（免费 Apple ID，7 天有效期）
3. 手机与电脑同一局域网（或经 Tailscale 互联），App 内「我的 → 设置」填服务端地址与 token，点「测试连接」确认 token 有效

## 说明

- 个人自用项目，音质上限 = 登录账号的实际权益；不做商用、不分发
- 依赖的第三方接口由社区维护，稳定性以其为限
