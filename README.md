<p align="center">
  <img src="Assets/AppIcon_preview.png" width="128" height="128" alt="GlanceTranslate App Icon" />
</p>

<h1 align="center">GlanceTranslate</h1>

<p align="center">
  轻量、无感、零服务器的 macOS 原生划词翻译菜单栏工具（专为 Apple Silicon / 开发者与英文阅读场景打造）
</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="License: MIT" /></a>
  <img src="https://img.shields.io/badge/Platform-macOS%20Apple%20Silicon-black.svg" alt="Platform: macOS Apple Silicon" />
  <img src="https://img.shields.io/badge/Swift-Native%20AppKit%20%2B%20SwiftUI-orange.svg" alt="Swift Native" />
</p>

---

## 核心特性

- **左键划词松手即译，全应用通用**：支持 Chrome、Safari、VS Code、Electron 应用、PDF 阅读器、OneNote、Notes 等几乎所有 macOS 软件（`AXUIElement` 优先直取 + 无痕剪贴板备份/还原兜底，并针对 VS Code 空选复制整行做了专项防误触）。
- **固定右上角原生毛玻璃 HUD**：
  - 永不抢占键盘焦点，全屏 App（如全屏 VS Code / Chrome）上方同样可见，不遮挡正文阅读区；
  - **无滚动条设计**：按译文长度自动扩宽与撑高，完整平铺显示；单次超过 1200 字符自动优雅截断保护；
  - **无自动倒计时消失**：一直停留便于细读，点击卡片外部任意位置（或按 `Esc` / `[×]`）立即关闭，点击卡片内复制/选字保持打开。
- **联网精翻 + 离线秒出双模（零自建服务器）**：
  - **联网精翻**：内置 **智谱 BigModel**（支持 SSE 流式输出与 GLM-4.5+ 自动关闭思考提速）及 **通用 OpenAI 兼容 API**（BYOK 直连，不经过任何中转服务器）；
  - **本地离线兜底**：基于 Apple 原生 `Translation` 框架（纯本地 0.1–0.2 秒响应、零额外内存负担），断网、未填 Key 或在线超时自动无缝降级。
- **计算机 / 编程领域术语优先**：
  - 在线 Prompt 与本地内置 120+ 高频 CS 歧义术语库协同工作，优先采用计算机语境译名（如 `segment → 段/内存段/报文段`、`flush → 刷新缓冲区`、`race condition → 竞态条件`、`handle → 句柄`），保留 `.map`、`undefined` 等代码标识符。
- **极简防误触与一键静音**：
  - 默认仅识别英语 → 简体中文（语言方向切换藏在后台设置中），自动静默过滤中文、纯数字、URL、本地路径、哈希与纯符号；
  - 支持菜单栏点击与全局快捷键（默认 `⌥M`）一键静音/恢复。

---

## 安装与使用

### 方式一：直接下载预编译安装包（推荐）

前往右侧 **[Releases](https://github.com/Mingqi-111/GlanceTranslate/releases)** 下载最新版 `GlanceTranslate-v1.0.0-macOS-arm64.dmg`（或 `.zip`）：

1. 打开 `.dmg`，将 `GlanceTranslate.app` 拖入 `Applications`（应用程序）文件夹。
2. 首次启动（因本地签名未经过 Apple 公证，如遇系统拦截请右键点击应用 →「打开」，或在「系统设置 → 隐私与安全性」底部点击「仍要打开」）。
3. 按提示前往 **系统设置 → 隐私与安全性 → 辅助功能** 勾选 `GlanceTranslate`，开启后约 2 秒内自动生效，无需重启。
4. 如需使用离线翻译，请确保在 **系统设置 → 通用 → 语言与地区 → 翻译语言** 中下载了「英语」与「中文（简体）」（或在软件「设置 → 语言与过滤」中一键拉起系统下载弹窗）。

### 方式二：从源码一键编译（无需完整 Xcode）

仅需 macOS Command Line Tools（`xcode-select --install`）即可直接编译并安装到 `/Applications/GlanceTranslate.app`：

```bash
git clone https://github.com/Mingqi-111/GlanceTranslate.git
cd GlanceTranslate
./build.sh
open /Applications/GlanceTranslate.app
```

> **提示**：如自行修改源码重新编译，因 ad-hoc 签名哈希会变化，请在重新启动前执行一次 `tccutil reset Accessibility com.local.glancetranslate` 后再重新勾选辅助功能权限。

---

## 隐私与 API Key 安全

- 本软件**不包含任何自有服务器或埋点统计**。
- 你的智谱 / OpenAI API Key 仅保存在本机 `~/Library/Application Support/GlanceTranslate/secrets.json`（文件权限严格限制为 `0600`，仅当前用户可读写），**绝不会写入代码仓库或应用包内**。
- 仅当你主动配置 API Key 并处于联网状态时，划选的英文文本才会由你的 Mac 直接通过 HTTPS 发送到你指定的接口地址；离线模式下所有翻译 100% 在本机完成。
- 本地诊断日志 `~/Library/Logs/GlanceTranslate.log` 只记录事件与文本长度等元数据，**不记录划选文本或译文内容**，每次启动时清空。

---

## 系统要求

- macOS 26+（无界面 Apple `TranslationSession` 离线翻译需 macOS 26 及以上；Apple Silicon Mac 实测表现最佳）
- 约 2 MB 磁盘空间，菜单栏常驻不占 Dock

---

## 项目结构

```text
GlanceTranslate/
├── Sources/
│   ├── AppDelegate.swift               # 菜单栏驻留、快捷键与权限监听
│   ├── GlobalInteractionMonitor.swift  # 左键划词监听、点击外部关闭、全局静音热键
│   ├── SelectionExtractor.swift        # AXUIElement + 无痕剪贴板双通道取词
│   ├── LanguageFilter.swift            # 英语识别、噪声过滤与 1200 字截断保护
│   ├── TranslationEngines.swift        # 智谱 / OpenAI SSE 流式翻译 + Apple 离线回退 + LRU 缓存
│   ├── CSTerminologyDictionary.swift   # 离线 CS 术语词表与技术报错纠偏
│   ├── HUDPanelController.swift        # 右上角非激活毛玻璃自适应 HUD（无滚动条）
│   ├── SettingsView.swift              # 后台设置面板与在线连接测速
│   ├── Models.swift                    # 配置模型与状态定义
│   ├── SecretsStore.swift              # 本机 0600 权限 API Key 存储
│   └── DebugLog.swift                  # 轻量本地运行诊断日志
├── Resources/AppIcon.icns              # macOS 原生应用图标
├── Scripts/generate_icon.swift         # 图标生成脚本
├── Assets/AppIcon_preview.png          # README 图标预览
├── build.sh                            # 一键编译并安装到 /Applications
├── package_release.sh                  # 打包 DMG 与 ZIP 发布产物
└── LICENSE                             # MIT 开源协议
```

---

## 开源协议

本项目基于 [MIT License](LICENSE) 开源，欢迎自由使用、修改与分发。
