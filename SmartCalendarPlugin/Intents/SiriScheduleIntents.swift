import AppIntents
import SwiftUI
import UIKit

/// 原生 Siri 语音/文本规划意图：安装后直接喊「嘿 Siri，用日程规划插件规划日程」
struct PlanScheduleIntent: AppIntent {
    static var title: LocalizedStringResource = "规划文字到苹果日历"
    static var description = IntentDescription("通过 Siri 识别语音、腾讯会议邀请或大段活动通知，自动写入系统原装苹果日历与提醒事项。")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "通知或语音文本", requestValueDialog: IntentDialog("请说出或提供需要规划的活动通知"))
    var text: String

    @Parameter(title: "自动避开时间冲突", default: true)
    var autoResolveConflicts: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("规划 \(\.$text) 到苹果日历")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        let outcome = await SchedulePlanningEngine.shared.plan(text: text)
        var items = outcome.items
        if autoResolveConflicts {
            items = EventKitManager.shared.autoResolveConflicts(items)
        }
        let saved = try EventKitManager.shared.saveToAppleCalendarAndReminders(items, settings: PluginSettingsStore.shared)
        let summary = "已写入原装苹果日历 \(saved.events) 条日程、提醒事项 \(saved.reminders) 条。"
        return .result(
            dialog: IntentDialog(stringLiteral: summary),
            view: SiriSnippetCardView(items: items, engineUsed: outcome.engineUsed)
        )
    }
}

/// 一键解析剪贴板中的微信群通知 / 腾讯会议链接
struct ParseClipboardScheduleIntent: AppIntent {
    static var title: LocalizedStringResource = "解析剪贴板到苹果日历"
    static var description = IntentDescription("读取剪贴板里的微信通知或腾讯会议链接，自动避开冲突并写入苹果日历与提醒。")
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        guard let clip = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !clip.isEmpty else {
            return .result(
                dialog: IntentDialog("剪贴板里目前没有文字，请先复制群通知或腾讯会议邀请。"),
                view: SiriSnippetCardView(items: [], engineUsed: "")
            )
        }

        let outcome = await SchedulePlanningEngine.shared.plan(text: clip)
        let resolved = EventKitManager.shared.autoResolveConflicts(outcome.items)
        let saved = try EventKitManager.shared.saveToAppleCalendarAndReminders(resolved, settings: PluginSettingsStore.shared)
        return .result(
            dialog: IntentDialog("已从剪贴板规划并写入 \(saved.events) 条日程、\(saved.reminders) 条提醒事项。"),
            view: SiriSnippetCardView(items: resolved, engineUsed: outcome.engineUsed)
        )
    }
}

struct SiriSnippetCardView: View {
    let items: [PlannedItem]
    let engineUsed: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "sparkles").foregroundStyle(.purple)
                Text("已写入苹果日历与提醒")
                    .font(.headline)
                Spacer()
                if !engineUsed.isEmpty {
                    Text(engineUsed).font(.caption2).foregroundStyle(.secondary)
                }
            }
            if items.isEmpty {
                Text("未识别到可规划的日程内容").font(.subheadline).foregroundStyle(.secondary)
            } else {
                ForEach(items.prefix(4)) { item in
                    HStack(spacing: 8) {
                        Image(systemName: item.kind == .reminder ? "circle" : "calendar")
                            .foregroundStyle(item.kind == .reminder ? .orange : .red)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Text(item.startDate.formatted(date: .abbreviated, time: item.isAllDay ? .omitted : .shortened))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                }
            }
        }
        .padding()
    }
}

struct SmartCalendarPluginShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: PlanScheduleIntent(),
            phrases: [
                "用\(.applicationName)规划日程",
                "让\(.applicationName)安排日程"
            ],
            shortTitle: "规划文字到日历",
            systemImageName: "sparkles"
        )
        AppShortcut(
            intent: ParseClipboardScheduleIntent(),
            phrases: [
                "用\(.applicationName)解析剪贴板",
                "把剪贴板加入\(.applicationName)"
            ],
            shortTitle: "解析剪贴板日程",
            systemImageName: "doc.on.clipboard"
        )
    }
}
