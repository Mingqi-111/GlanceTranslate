import Foundation
import AppKit
import SwiftUI
import Combine
import Translation

enum SettingsTab: String, CaseIterable, Identifiable {
    case engine = "翻译引擎"
    case language = "语言与过滤"
    case behavior = "显示与权限"

    var id: String { rawValue }
}

@MainActor
final class SettingsUIModel: ObservableObject {
    @Published var selectedTab: SettingsTab = .engine
    @Published var revealZhipuKey: Bool = false
    @Published var revealOpenAIKey: Bool = false

    // Connection speed test state
    @Published var isTestingConnection: Bool = false
    @Published var testOutput: String = ""
    @Published var testSuccess: Bool = false

    // Offline pack status
    @Published var offlinePackStatusText: String = "检测中…"
    @Published var offlinePackInstalled: Bool = false

    // Accessibility permission status
    @Published var isAccessibilityGranted: Bool = false

    // Exclusion input
    @Published var newExcludedBundleID: String = ""
}

struct SettingsRootView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var ui: SettingsUIModel

    let onShortcutChanged: (MuteShortcutOption) -> Void
    let onTestConnection: () -> Void
    let onRefreshPackStatus: () -> Void
    let onDownloadPack: () -> Void
    let onOpenAccessibilitySettings: () -> Void
    let onRefreshPermission: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            // Top segmented navigation
            Picker("", selection: Binding(get: { ui.selectedTab }, set: { ui.selectedTab = $0 })) {
                ForEach(SettingsTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 12)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch ui.selectedTab {
                    case .engine:
                        engineTab
                    case .language:
                        languageTab
                    case .behavior:
                        behaviorTab
                    }
                }
                .padding(20)
            }
        }
        .frame(width: 520, height: 470)
    }

    private var engineTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("主翻译引擎")
                    .font(.headline)
                Picker("", selection: Binding(get: { settings.engineKind }, set: { settings.engineKind = $0 })) {
                    ForEach(OnlineEngineKind.allCases) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                Text("仅保留智谱 BigModel、通用 OpenAI 兼容接口与 Apple 本地离线，零自建服务器。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if settings.engineKind == .zhipu {
                GroupBox("智谱 BigModel 配置") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("API Key")
                                .frame(width: 72, alignment: .trailing)
                            if ui.revealZhipuKey {
                                TextField("输入智谱 API Key", text: Binding(get: { settings.zhipuApiKey }, set: { settings.zhipuApiKey = $0 }))
                                    .textFieldStyle(.roundedBorder)
                            } else {
                                SecureField("输入智谱 API Key", text: Binding(get: { settings.zhipuApiKey }, set: { settings.zhipuApiKey = $0 }))
                                    .textFieldStyle(.roundedBorder)
                            }
                            Button("粘贴") {
                                if let pasted = NSPasteboard.general.string(forType: .string) {
                                    settings.zhipuApiKey = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
                                }
                            }
                            .controlSize(.small)
                            Button(ui.revealZhipuKey ? "隐藏" : "显示") {
                                ui.revealZhipuKey.toggle()
                            }
                            .controlSize(.small)
                        }

                        HStack {
                            Text("模型名称")
                                .frame(width: 72, alignment: .trailing)
                            TextField("例如 glm-4-flash", text: Binding(get: { settings.zhipuModel }, set: { settings.zhipuModel = $0 }))
                                .textFieldStyle(.roundedBorder)
                        }

                        HStack(spacing: 6) {
                            Spacer().frame(width: 76)
                            Text("常用推荐：")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            ForEach(["glm-4-flash", "glm-4.5-flash", "glm-4-air"], id: \.self) { preset in
                                Button(preset) {
                                    settings.zhipuModel = preset
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }
                        }

                        HStack {
                            Text("接口地址")
                                .frame(width: 72, alignment: .trailing)
                            TextField("https://open.bigmodel.cn/api/paas/v4/chat/completions", text: Binding(get: { settings.zhipuBaseURL }, set: { settings.zhipuBaseURL = $0 }))
                                .textFieldStyle(.roundedBorder)
                        }

                        Toggle("关闭思考模式（GLM-4.5+ 系列提速，避免思考拖慢划词）", isOn: Binding(get: { settings.zhipuDisableThinking }, set: { settings.zhipuDisableThinking = $0 }))
                            .font(.subheadline)
                            .padding(.leading, 78)
                    }
                    .padding(8)
                }
            }

            if settings.engineKind == .openai {
                GroupBox("通用 OpenAI 兼容 API 配置") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("API Key")
                                .frame(width: 72, alignment: .trailing)
                            if ui.revealOpenAIKey {
                                TextField("sk-...", text: Binding(get: { settings.openaiApiKey }, set: { settings.openaiApiKey = $0 }))
                                    .textFieldStyle(.roundedBorder)
                            } else {
                                SecureField("sk-...", text: Binding(get: { settings.openaiApiKey }, set: { settings.openaiApiKey = $0 }))
                                    .textFieldStyle(.roundedBorder)
                            }
                            Button("粘贴") {
                                if let pasted = NSPasteboard.general.string(forType: .string) {
                                    settings.openaiApiKey = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
                                }
                            }
                            .controlSize(.small)
                            Button(ui.revealOpenAIKey ? "隐藏" : "显示") {
                                ui.revealOpenAIKey.toggle()
                            }
                            .controlSize(.small)
                        }

                        HStack {
                            Text("模型名称")
                                .frame(width: 72, alignment: .trailing)
                            TextField("例如 gpt-4o-mini / deepseek-chat", text: Binding(get: { settings.openaiModel }, set: { settings.openaiModel = $0 }))
                                .textFieldStyle(.roundedBorder)
                        }

                        HStack {
                            Text("接口地址")
                                .frame(width: 72, alignment: .trailing)
                            TextField("https://api.openai.com/v1/chat/completions", text: Binding(get: { settings.openaiBaseURL }, set: { settings.openaiBaseURL = $0 }))
                                .textFieldStyle(.roundedBorder)
                        }
                    }
                    .padding(8)
                }
            }

            if settings.engineKind != .offlineOnly {
                GroupBox("离线兜底与连接测速") {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle("断网、未填 Key 或超时时自动回退 Apple 本地离线翻译", isOn: Binding(get: { settings.autoFallbackToOffline }, set: { settings.autoFallbackToOffline = $0 }))

                        HStack {
                            Text("在线首字超时：")
                            Stepper(
                                value: Binding(get: { settings.onlineTimeoutSeconds }, set: { settings.onlineTimeoutSeconds = $0 }),
                                in: 1.5...10.0,
                                step: 0.5
                            ) {
                                Text(String(format: "%.1f 秒", settings.onlineTimeoutSeconds))
                                    .monospacedDigit()
                            }
                            Spacer()
                            Button(ui.isTestingConnection ? "测试中…" : "测试连接与耗时") {
                                onTestConnection()
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(ui.isTestingConnection || !settings.activeOnlineCredentialsConfigured)
                        }

                        if !ui.testOutput.isEmpty {
                            Text(ui.testOutput)
                                .font(.caption)
                                .foregroundStyle(ui.testSuccess ? .green : .red)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(8)
                }
            } else {
                GroupBox("Apple 本地离线模式") {
                    Text("当前锁定为纯本地 Apple Translation 框架：完全离线、0.1–0.2 秒响应、0 额外内存负担、数据不出本机。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(8)
                }
            }
        }
    }

    private var languageTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            GroupBox("后台语言方向（不在划词界面打扰）") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("识别源语言")
                            .frame(width: 84, alignment: .trailing)
                        Picker("", selection: Binding(
                            get: { settings.sourceLanguage },
                            set: {
                                settings.sourceLanguage = $0
                                onRefreshPackStatus()
                            }
                        )) {
                            ForEach(SourceLanguageMode.allCases) { src in
                                Text(src.title).tag(src)
                            }
                        }
                        .labelsHidden()
                    }

                    HStack {
                        Text("翻译目标语")
                            .frame(width: 84, alignment: .trailing)
                        Picker("", selection: Binding(
                            get: { settings.targetLanguage },
                            set: {
                                settings.targetLanguage = $0
                                onRefreshPackStatus()
                            }
                        )) {
                            ForEach(TargetLanguageOption.allCases) { tgt in
                                Text(tgt.title).tag(tgt)
                            }
                        }
                        .labelsHidden()
                    }

                    Text("默认「仅识别英语 → 简体中文」：划选中文、纯数字、URL 或代码符号时自动静默忽略，防止误触。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.leading, 88)

                    Toggle("计算机 / 编程领域词汇优先（如 segment → 内存段/报文段、flush → 刷新缓冲区）", isOn: Binding(get: { settings.preferCSDomain }, set: { settings.preferCSDomain = $0 }))
                        .font(.subheadline)
                        .padding(.top, 4)

                    Text("在线大模型会优先按 CS 语境精翻并保留代码标识符；离线模式下会同步启用内置 CS 高频歧义术语库与技术报错纠偏。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.leading, 20)

                    Divider()

                    HStack {
                        Text("Apple 离线包状态：")
                            .font(.subheadline)
                        Text(ui.offlinePackStatusText)
                            .font(.subheadline)
                            .foregroundStyle(ui.offlinePackInstalled ? .green : .orange)
                        Spacer()
                        if !ui.offlinePackInstalled {
                            Button("下载语言包") {
                                onDownloadPack()
                            }
                            .controlSize(.small)
                        } else {
                            Button("刷新") {
                                onRefreshPackStatus()
                            }
                            .controlSize(.small)
                        }
                    }
                }
                .padding(8)
            }

            GroupBox("排除应用黑名单（这些软件内不触发划词翻译）") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        TextField("输入 Bundle ID（如 com.apple.Terminal）", text: Binding(get: { ui.newExcludedBundleID }, set: { ui.newExcludedBundleID = $0 }))
                            .textFieldStyle(.roundedBorder)
                        Button("添加") {
                            let clean = ui.newExcludedBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !clean.isEmpty && !settings.excludedBundleIDs.contains(clean) {
                                settings.excludedBundleIDs.append(clean)
                                ui.newExcludedBundleID = ""
                            }
                        }
                    }

                    if settings.excludedBundleIDs.isEmpty {
                        Text("当前无排除应用（VS Code、Chrome、Safari、PDF、Notes 等全部生效）。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(settings.excludedBundleIDs, id: \.self) { bid in
                            HStack {
                                Text(bid)
                                    .font(.system(.caption, design: .monospaced))
                                Spacer()
                                Button("移除") {
                                    settings.excludedBundleIDs.removeAll { $0 == bid }
                                }
                                .buttonStyle(.borderless)
                                .foregroundStyle(.red)
                                .controlSize(.small)
                            }
                        }
                    }
                }
                .padding(8)
            }
        }
    }

    private var behaviorTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            GroupBox("右上角 HUD 显示与关闭") {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("在译文底部显示 1 行原文摘要", isOn: Binding(get: { settings.showSourcePreview }, set: { settings.showSourcePreview = $0 }))

                    Text("• 卡片固定在当前屏幕右上角，永不抢焦点，无滚动条，按内容自动扩充宽高。\n• 无自动消失倒计时：点击卡片外任意界面（或按 Esc）立即关闭。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(8)
            }

            GroupBox("一键静音快捷键") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("静音 / 恢复快捷键：")
                        Picker("", selection: Binding(
                            get: { settings.muteShortcut },
                            set: { newVal in
                                settings.muteShortcut = newVal
                                onShortcutChanged(newVal)
                            }
                        )) {
                            ForEach(MuteShortcutOption.allCases) { opt in
                                Text(opt.title).tag(opt)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 160)
                    }
                    Text("按下快捷键即可在任意软件中一键静音或恢复划词翻译，菜单栏图标会同步变灰提示。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(8)
            }

            GroupBox("系统辅助功能权限（支持 VS Code / Chrome 任意软件必需）") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Circle()
                            .fill(ui.isAccessibilityGranted ? Color.green : Color.orange)
                            .frame(width: 9, height: 9)
                        Text(ui.isAccessibilityGranted ? "已获得「辅助功能」权限，可全应用划词翻译" : "尚未授权「辅助功能」，划词监听与取词将无法生效")
                            .font(.subheadline)
                            .foregroundStyle(ui.isAccessibilityGranted ? Color.primary : Color.orange)
                        Spacer()
                    }

                    HStack(spacing: 10) {
                        Button("打开系统辅助功能设置") {
                            onOpenAccessibilitySettings()
                        }
                        .buttonStyle(.borderedProminent)

                        Button("重新检测权限") {
                            onRefreshPermission()
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(8)
            }
        }
    }
}
