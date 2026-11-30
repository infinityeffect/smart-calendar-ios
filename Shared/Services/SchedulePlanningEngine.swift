import Foundation

/// 统一规划调度器：串联「网页链接抓取 → 云端大模型 / Apple 端侧兜底 → EventKit 实时冲突检测」
@MainActor
final class SchedulePlanningEngine {
    static let shared = SchedulePlanningEngine()

    func plan(text: String, sharedURL: URL? = nil) async -> PlanningOutcome {
        let settings = PluginSettingsStore.shared
        settings.reloadFromDisk()

        let eventKit = EventKitManager.shared
        await eventKit.checkAndRequestPermissions()

        var combinedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = sharedURL, !combinedText.contains(url.absoluteString) {
            combinedText = combinedText.isEmpty ? url.absoluteString : "\(combinedText)\n\(url.absoluteString)"
        }

        var pageContext: String?
        if settings.fetchSharedUrls {
            let detectedUrl = sharedURL?.absoluteString ?? AppleSiriTextParser.shared.extractFirstURL(in: combinedText)
            if let u = detectedUrl {
                pageContext = await CloudLLMParser.shared.fetchWebPageSummary(urlString: u)
            }
        }

        var items: [PlannedItem] = []
        var engineUsed = "Apple 端侧识别"
        var notice = ""

        if settings.canUseCloudLLM {
            do {
                let cloudItems = try await CloudLLMParser.shared.parse(
                    text: combinedText,
                    pageContext: pageContext,
                    baseUrl: settings.apiBaseUrl,
                    model: settings.modelName,
                    apiKey: settings.apiKey
                )
                if !cloudItems.isEmpty {
                    items = cloudItems
                    engineUsed = "AI · \(settings.modelName)"
                }
            } catch {
                notice = "大模型调用失败，已自动切回 Apple 端侧识别：\(error.localizedDescription)"
            }
        }

        if items.isEmpty {
            let fullInput = [combinedText, pageContext].compactMap { $0 }.joined(separator: "\n")
            items = AppleSiriTextParser.shared.parse(text: fullInput)
            if notice.isEmpty && !settings.canUseCloudLLM {
                notice = "当前使用 Apple 端侧离线识别（可在「插件配置」填入 DeepSeek Key 开启大模型深度规划）。"
            }
        }

        let enriched = eventKit.enrichWithConflictsAndSlots(items)
        return PlanningOutcome(items: enriched, engineUsed: engineUsed, notice: notice)
    }
}
