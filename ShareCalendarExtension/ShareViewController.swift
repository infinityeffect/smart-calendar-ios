import UIKit
import SwiftUI
import UniformTypeIdentifiers

/// 原生 iOS Share Extension（系统共享扩展插件入口）
/// 在微信、Safari、邮件、备忘录、腾讯文档中选中文字或点击分享 → 选择「规划到苹果日历」即可原地弹出规划卡片
final class ShareViewController: UIViewController {
    private var hostingController: UIHostingController<ShareExtensionRootView>?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground

        let rootView = ShareExtensionRootView(
            loadSharedPayload: { [weak self] in
                await self?.extractSharedInput() ?? ("", nil)
            },
            onDismiss: { [weak self] in
                self?.extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
            }
        )

        let host = UIHostingController(rootView: rootView)
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        host.didMove(toParent: self)
        self.hostingController = host
    }

    /// 异步提取来自微信 / Safari / 备忘录等应用的共享文本或链接
    private func extractSharedInput() async -> (String, URL?) {
        guard let extensionItems = extensionContext?.inputItems as? [NSExtensionItem] else {
            return ("", nil)
        }

        var collectedTexts: [String] = []
        var foundURL: URL?

        for extItem in extensionItems {
            if let attrText = extItem.attributedContentText?.string,
               !attrText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                collectedTexts.append(attrText)
            }

            for provider in extItem.attachments ?? [] {
                if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                    if let url = await loadURL(from: provider) {
                        foundURL = foundURL ?? url
                    }
                }
                if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                    if let text = await loadText(from: provider), !text.isEmpty {
                        collectedTexts.append(text)
                    }
                }
            }
        }

        let uniqueText = collectedTexts
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")

        return (uniqueText, foundURL)
    }

    private func loadText(from provider: NSItemProvider) async -> String? {
        await withCheckedContinuation { cont in
            provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { item, _ in
                if let str = item as? String {
                    cont.resume(returning: str)
                } else if let data = item as? Data, let str = String(data: data, encoding: .utf8) {
                    cont.resume(returning: str)
                } else {
                    cont.resume(returning: nil)
                }
            }
        }
    }

    private func loadURL(from provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { cont in
            provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { item, _ in
                if let url = item as? URL {
                    cont.resume(returning: url)
                } else if let str = item as? String, let url = URL(string: str) {
                    cont.resume(returning: url)
                } else {
                    cont.resume(returning: nil)
                }
            }
        }
    }
}

/// Share Extension 内部的 SwiftUI 毛玻璃规划界面
struct ShareExtensionRootView: View {
    let loadSharedPayload: () async -> (String, URL?)
    let onDismiss: () -> Void

    @State private var rawText = ""
    @State private var sharedURL: URL?
    @State private var items: [PlannedItem] = []
    @State private var engineUsed = ""
    @State private var notice = ""
    @State private var isLoading = true
    @State private var isCommitting = false
    @State private var doneBanner: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let banner = doneBanner {
                        VStack(spacing: 12) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 52))
                                .foregroundStyle(.green)
                            Text(banner)
                                .font(.headline)
                                .multilineTextAlignment(.center)
                            Text("已写入你的系统原装苹果日历 / 提醒事项，并将自动同步至 iCloud")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 48)
                    } else if isLoading {
                        VStack(spacing: 12) {
                            ProgressView()
                                .scaleEffect(1.2)
                            Text("正在智能解析日程与检测冲突…")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 56)
                    } else {
                        // Collapsible raw input preview / re-parse box
                        DisclosureGroup("原文内容（可修改后重新解析）") {
                            VStack(alignment: .trailing, spacing: 8) {
                                TextEditor(text: $rawText)
                                    .frame(minHeight: 88)
                                    .padding(6)
                                    .background(Color(.secondarySystemGroupedBackground))
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                Button("重新解析") {
                                    Task { await runPlan() }
                                }
                                .font(.caption.weight(.semibold))
                            }
                            .padding(.top, 6)
                        }
                        .font(.caption.weight(.semibold))
                        .padding(12)
                        .background(Color(.systemBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 12))

                        PlannerEditorView(
                            items: $items,
                            engineUsed: engineUsed,
                            notice: notice,
                            onRecomputeConflicts: {
                                items = EventKitManager.shared.enrichWithConflictsAndSlots(items)
                            },
                            onAutoResolveAll: {
                                items = EventKitManager.shared.autoResolveConflicts(items)
                            },
                            onCommit: {
                                commitAndClose()
                            },
                            isCommitting: isCommitting
                        )
                    }
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("✦ 规划到苹果日历")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { onDismiss() }
                }
            }
        }
        .task {
            let (text, url) = await loadSharedPayload()
            self.rawText = text
            self.sharedURL = url
            await runPlan()
        }
    }

    @MainActor
    private func runPlan() async {
        isLoading = true
        let outcome = await SchedulePlanningEngine.shared.plan(text: rawText, sharedURL: sharedURL)
        self.items = outcome.items
        self.engineUsed = outcome.engineUsed
        self.notice = outcome.notice
        isLoading = false
    }

    @MainActor
    private func commitAndClose() {
        isCommitting = true
        do {
            let saved = try EventKitManager.shared.saveToAppleCalendarAndReminders(items, settings: PluginSettingsStore.shared)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            doneBanner = "已添加 \(saved.events) 条日程、\(saved.reminders) 条提醒"
            isCommitting = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.15) {
                onDismiss()
            }
        } catch {
            isCommitting = false
            notice = "写入失败（请先打开「日程规划插件」授予日历与提醒权限）：\(error.localizedDescription)"
        }
    }
}
