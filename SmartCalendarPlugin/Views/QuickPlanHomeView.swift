import SwiftUI
import UIKit

/// 轻量宿主 App 首页：支持粘贴剪贴板测试规划、查看插件激活指引、一键直达系统苹果日历与提醒事项
struct QuickPlanHomeView: View {
    @EnvironmentObject var eventKit: EventKitManager
    @EnvironmentObject var settings: PluginSettingsStore
    @Environment(\.openURL) private var openURL

    @State private var inputText = ""
    @State private var items: [PlannedItem] = []
    @State private var engineUsed = ""
    @State private var notice = ""
    @State private var isParsing = false
    @State private var isCommitting = false
    @State private var toastText: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // How-to Banner for Share Extension + Siri
                    VStack(alignment: .leading, spacing: 6) {
                        Label("已作为系统日历文字插件就绪", systemImage: "puzzlepiece.extension.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.blue)
                        Text("在微信、Safari、邮件中选中通知或点击「共享」→ 选择「规划到苹果日历」，即可原地弹窗解析并写入系统日历；也可直接喊「嘿 Siri，用日程规划插件规划日程」。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.blue.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 14))

                    // Direct Open Apple Calendar / Reminders Shortcuts
                    HStack(spacing: 10) {
                        Button {
                            if let url = URL(string: "calshow://") { openURL(url) }
                        } label: {
                            Label("打开苹果日历", systemImage: "calendar")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                        }
                        .buttonStyle(.bordered)
                        .tint(.red)

                        Button {
                            if let url = URL(string: "x-apple-reminderkit://") { openURL(url) }
                        } label: {
                            Label("打开提醒事项", systemImage: "checklist")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                        }
                        .buttonStyle(.bordered)
                        .tint(.orange)
                    }

                    // Quick Paste & Plan Card
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("直接粘贴文本规划")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Button("粘贴剪贴板") {
                                if let s = UIPasteboard.general.string { inputText = s }
                            }
                            .font(.caption.weight(.semibold))

                            Button("示例") {
                                inputText = """
                                林明远 邀请您参加腾讯会议
                                会议主题：智能日历插件体验评审
                                会议时间：明天 15:00-16:00
                                https://meeting.tencent.com/dm/Demo8888
                                #腾讯会议：864-219-503
                                会议密码：2026

                                另：请于后天 22:00 前提交阶段总结报告。
                                """
                            }
                            .font(.caption)
                        }

                        TextEditor(text: $inputText)
                            .frame(minHeight: 120)
                            .padding(8)
                            .background(Color(.secondarySystemGroupedBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 12))

                        Button {
                            Task { await runParse() }
                        } label: {
                            HStack {
                                if isParsing {
                                    ProgressView().tint(.white)
                                } else {
                                    Image(systemName: "sparkles")
                                }
                                Text(isParsing ? "正在解析与冲突检测…" : "✦ 解析并规划")
                                    .fontWeight(.semibold)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isParsing)
                    }
                    .padding(14)
                    .background(Color(.systemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .shadow(color: .black.opacity(0.04), radius: 6, y: 2)

                    if let toast = toastText {
                        Text(toast)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.green)
                            .padding(.horizontal, 4)
                    }

                    PlannerEditorView(
                        items: $items,
                        engineUsed: engineUsed,
                        notice: notice,
                        onRecomputeConflicts: {
                            items = eventKit.enrichWithConflictsAndSlots(items)
                        },
                        onAutoResolveAll: {
                            items = eventKit.autoResolveConflicts(items)
                        },
                        onCommit: {
                            commitItems()
                        },
                        isCommitting: isCommitting
                    )
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("✦ 日程规划插件")
        }
    }

    @MainActor
    private func runParse() async {
        toastText = nil
        isParsing = true
        let outcome = await SchedulePlanningEngine.shared.plan(text: inputText)
        items = outcome.items
        engineUsed = outcome.engineUsed
        notice = outcome.notice
        isParsing = false
    }

    @MainActor
    private func commitItems() {
        isCommitting = true
        do {
            let res = try eventKit.saveToAppleCalendarAndReminders(items, settings: settings)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            toastText = "✓ 已成功写入苹果日历 \(res.events) 条日程、提醒事项 \(res.reminders) 条"
            items = []
            inputText = ""
            notice = ""
        } catch {
            notice = "写入失败：\(error.localizedDescription)"
        }
        isCommitting = false
    }
}
