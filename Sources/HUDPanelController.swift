import Foundation
import AppKit
import SwiftUI
import Combine
import Translation

/// Non-activating frosted glass NSPanel that never steals keyboard focus or activates the app.
final class NonActivatingHUDPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerRadius = 12
        view.layer?.masksToBounds = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

struct HUDCardView: View {
    @ObservedObject var model: HUDViewModel
    let contentWidth: CGFloat
    let onCopy: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Ultra-clean top bar (NO language pickers, NO pin button)
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(model.errorMessage != nil ? Color.red : (model.badge.isOnline ? Color.green : Color.blue))
                        .frame(width: 7, height: 7)

                    Text(model.badge.label)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    if let sec = model.elapsedSeconds {
                        Text(String(format: "%.2fs", sec))
                            .font(.system(size: 10.5, weight: .regular, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    } else if model.isLoading || model.isStreaming {
                        ProgressView()
                            .controlSize(.mini)
                            .scaleEffect(0.75)
                    }
                }

                Spacer(minLength: 8)

                Button(action: onCopy) {
                    HStack(spacing: 3) {
                        Image(systemName: model.copiedFeedback ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 11))
                        if model.copiedFeedback {
                            Text("已复制")
                                .font(.system(size: 10.5))
                        }
                    }
                    .foregroundStyle(model.copiedFeedback ? .green : .secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(model.translatedText.isEmpty)
                .help("复制译文")

                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(4)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("关闭 (Esc)")
            }

            Divider()
                .opacity(0.45)

            // Translation body — NO ScrollView, expands dynamically to show full text
            if let err = model.errorMessage {
                Text(err)
                    .font(.system(size: 13))
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            } else if model.isLoading && model.translatedText.isEmpty {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("正在翻译…")
                        .font(.system(size: 13.5))
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            } else {
                Text(model.translatedText)
                    .font(.system(size: 14.5, weight: .regular))
                    .lineSpacing(4)
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Optional 1-line source snippet & truncation hint
            if model.wasTruncated || (model.showSourcePreview && !model.sourceText.isEmpty) {
                VStack(alignment: .leading, spacing: 3) {
                    if model.showSourcePreview && !model.sourceText.isEmpty {
                        Text(model.sourceText.replacingOccurrences(of: "\n", with: " "))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    if model.wasTruncated {
                        Text("原文较长，已翻译前 \(AppSettings.maxInputCharacters) 字符")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.orange.opacity(0.85))
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(width: contentWidth, alignment: .leading)
        .background(VisualEffectBackground())
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.75)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

@MainActor
final class HUDPanelController {
    let viewModel = HUDViewModel()

    private var panel: NonActivatingHUDPanel?
    private var hostingView: NSHostingView<HUDCardView>?
    private var activeScreen: NSScreen?
    private var currentWidth: CGFloat = 340
    private var copyFeedbackTask: Task<Void, Never>?

    var onClosed: (() -> Void)?

    var isVisible: Bool {
        panel?.isVisible ?? false
    }

    func contains(screenPoint: CGPoint) -> Bool {
        guard let panel, panel.isVisible else { return false }
        return panel.frame.contains(screenPoint)
    }

    func showOrUpdate(onScreenContaining mousePoint: CGPoint? = nil) {
        if let pt = mousePoint {
            activeScreen = NSScreen.screens.first(where: { $0.frame.contains(pt) }) ?? NSScreen.main ?? NSScreen.screens.first
        } else if activeScreen == nil {
            activeScreen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main ?? NSScreen.screens.first
        }

        ensurePanel()
        layoutAndPosition()

        if let panel, !panel.isVisible {
            panel.alphaValue = 0.0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.14
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 1.0
            }
        }
    }

    func updateLayoutIfVisible() {
        guard let panel, panel.isVisible else { return }
        layoutAndPosition()
    }

    func hide() {
        guard let panel, panel.isVisible else { return }
        panel.orderOut(nil)
        onClosed?()
    }

    private func ensurePanel() {
        guard panel == nil else { return }

        let p = NonActivatingHUDPanel(
            contentRect: NSRect(x: 0, y: 0, width: 340, height: 100),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isFloatingPanel = true
        p.hidesOnDeactivate = false
        p.becomesKeyOnlyIfNeeded = true
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.isMovableByWindowBackground = false

        let host = NSHostingView(rootView: makeCardView(width: 340))
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.clear.cgColor
        p.contentView = host

        self.panel = p
        self.hostingView = host
    }

    private func makeCardView(width: CGFloat) -> HUDCardView {
        HUDCardView(
            model: viewModel,
            contentWidth: width,
            onCopy: { [weak self] in
                self?.copyTranslatedText()
            },
            onClose: { [weak self] in
                self?.hide()
            }
        )
    }

    private func computePreferredWidth(for screen: NSScreen) -> CGFloat {
        let visibleW = screen.visibleFrame.width
        let charCount = max(viewModel.translatedText.count, viewModel.sourceText.count / 2)

        if charCount <= 70 {
            return min(340, visibleW * 0.35)
        } else if charCount <= 200 {
            return min(430, visibleW * 0.40)
        } else {
            return min(520, visibleW * 0.44)
        }
    }

    private func layoutAndPosition() {
        guard let panel, let hostingView else { return }
        let screen = activeScreen ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen else { return }

        let visible = screen.visibleFrame
        let maxAllowedHeight = visible.height * 0.80
        var targetWidth = computePreferredWidth(for: screen)

        hostingView.rootView = makeCardView(width: targetWidth)
        hostingView.frame = NSRect(x: 0, y: 0, width: targetWidth, height: 10)
        hostingView.layoutSubtreeIfNeeded()
        var fitted = hostingView.fittingSize

        // If tall multi-line content still approaches screen height, expand width further so NO scrollbar is ever needed
        if fitted.height > maxAllowedHeight {
            let expandedWidth = min(680, visible.width * 0.56)
            if expandedWidth > targetWidth {
                targetWidth = expandedWidth
                hostingView.rootView = makeCardView(width: targetWidth)
                hostingView.frame = NSRect(x: 0, y: 0, width: targetWidth, height: 10)
                hostingView.layoutSubtreeIfNeeded()
                fitted = hostingView.fittingSize
            }
        }

        currentWidth = targetWidth
        let finalHeight = max(72, min(ceil(fitted.height), visible.height - 28))
        let finalWidth = ceil(targetWidth)

        // Anchor strictly to top-right corner of the active screen
        let marginRight: CGFloat = 16
        let marginTop: CGFloat = 12
        let x = visible.maxX - finalWidth - marginRight
        let y = visible.maxY - finalHeight - marginTop

        let newFrame = NSRect(x: x, y: y, width: finalWidth, height: finalHeight)
        hostingView.frame = NSRect(x: 0, y: 0, width: finalWidth, height: finalHeight)
        panel.setFrame(newFrame, display: true)
    }

    private func copyTranslatedText() {
        let text = viewModel.translatedText
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)

        viewModel.copiedFeedback = true
        copyFeedbackTask?.cancel()
        copyFeedbackTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            guard !Task.isCancelled else { return }
            self?.viewModel.copiedFeedback = false
        }
    }
}

/// On-demand tiny helper window for downloading Apple Translation offline language packs when user switches languages in Settings.
@MainActor
final class PackDownloadState: ObservableObject {
    @Published var config: TranslationSession.Configuration?
    @Published var message: String = "正在拉起系统语言包下载弹窗…"
    @Published var finished: Bool = false

    func start(source: String, target: String) {
        finished = false
        message = "正在拉起系统下载弹窗（\(source) → \(target)）…"
        config = TranslationSession.Configuration(
            source: Locale.Language(identifier: source),
            target: Locale.Language(identifier: target)
        )
    }
}

struct PackDownloaderSheetView: View {
    @ObservedObject var state: PackDownloadState
    let onDone: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Text("Apple 离线语言包下载")
                .font(.headline)
            Text(state.message)
                .font(.subheadline)
                .foregroundStyle(state.finished ? .green : .secondary)
                .multilineTextAlignment(.center)
            Button(state.finished ? "完成" : "关闭") {
                onDone()
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(20)
        .frame(width: 340, height: 150)
        .translationTask(state.config) { session in
            do {
                try await session.prepareTranslation()
                await MainActor.run {
                    state.message = "✅ 语言包已安装完成，可离线使用！"
                    state.finished = true
                }
            } catch {
                await MainActor.run {
                    state.message = "下载未完成：\(error.localizedDescription)"
                }
            }
        }
    }
}
