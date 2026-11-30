import Foundation

/// 云端大模型智能解析客户端（兼容 DeepSeek / OpenAI / Kimi / 通义千问）
/// 同时内置轻量级网页标题抓取，辅助解析分享进来的活动网页与腾讯链接。
final class CloudLLMParser {
    static let shared = CloudLLMParser()

    private struct LLMResponseEnvelope: Decodable {
        struct Choice: Decodable {
            struct Message: Decodable { let content: String? }
            let message: Message?
        }
        let choices: [Choice]?
    }

    private struct ExtractedPayload: Decodable {
        let items: [RawItem]?
        let events: [RawItem]?
    }

    private struct RawItem: Decodable {
        let kind: String?
        let title: String?
        let date: String?
        let endDate: String?
        let startTime: String?
        let endTime: String?
        let allDay: Bool?
        let location: String?
        let url: String?
        let notes: String?
        let priority: String?
    }

    func fetchWebPageSummary(urlString: String) async -> String? {
        guard let url = URL(string: urlString),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return nil }

        var req = URLRequest(url: url, timeoutInterval: 4.5)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  let html = String(data: data.prefix(100_000), encoding: .utf8) else { return nil }

            let title = firstCapture(in: html, pattern: "<title[^>]*>([\\s\\S]*?)</title>")
                ?? firstCapture(in: html, pattern: "og:title[\"'][^>]+content=[\"']([^\"']+)[\"']")
            let desc = firstCapture(in: html, pattern: "description[\"'][^>]+content=[\"']([^\"']+)[\"']")

            let parts = [
                title.map { "网页标题：\($0.trimmingCharacters(in: .whitespacesAndNewlines))" },
                desc.map { "网页摘要：\($0.trimmingCharacters(in: .whitespacesAndNewlines))" }
            ].compactMap { $0 }
            return parts.isEmpty ? nil : parts.joined(separator: "\n")
        } catch {
            return nil
        }
    }

    func parse(
        text: String,
        pageContext: String?,
        baseUrl: String,
        model: String,
        apiKey: String
    ) async throws -> [PlannedItem] {
        let trimmedBase = baseUrl.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let endpoint = URL(string: "\(trimmedBase)/chat/completions") else {
            throw NSError(domain: "CloudLLM", code: -1, userInfo: [NSLocalizedDescriptionKey: "API 地址格式不正确"])
        }

        let now = Date()
        let clockFormatter = DateFormatter()
        clockFormatter.locale = Locale(identifier: "zh_CN")
        clockFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss (EEEE)"
        let clockLine = "【系统实时时钟】现在是 \(clockFormatter.string(from: now))，时区 \(TimeZone.current.identifier)。"

        let systemPrompt = """
        你是苹果日历与提醒事项的智能日程规划插件。请从中文大段通知、腾讯会议邀请或活动网页摘要中抽取全部日程（event）和提醒事项（reminder）。
        只输出严格 JSON，不要解释、不要 Markdown 代码块：
        {"items":[{"kind":"event|reminder","title":"<=22字标题","date":"YYYY-MM-DD","endDate":"YYYY-MM-DD","startTime":"HH:MM","endTime":"HH:MM","allDay":false,"location":"地点或会议号","url":"会议或活动链接","notes":"会议密码或补充","priority":"none|low|medium|high"}]}
        规则：
        1. 永远以用户消息第一行的系统实时时钟作为「现在」换算今天/明天/下周三等相对日期。
        2. 会议、讲座、活动、跨天行程 → kind="event"；作业、DDL、材料提交、报名截止 → kind="reminder"。
        3. 腾讯会议邀请请抽出主题、起止时间、会议号写入 location、密码写入 notes、链接写入 url。
        4. 不编造原文中不存在的链接或地点。
        """

        var userContent = "\(clockLine)\n\n【待规划文本】\n\"\"\"\n\(text)\n\"\"\""
        if let ctx = pageContext, !ctx.isEmpty {
            userContent += "\n\n【网页抓取信息】\n\(ctx)"
        }

        let bodyObj: [String: Any] = [
            "model": model,
            "temperature": 0.1,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": userContent]
            ],
            "response_format": ["type": "json_object"]
        ]

        var req = URLRequest(url: endpoint, timeoutInterval: 25)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        req.httpBody = try JSONSerialization.data(withJSONObject: bodyObj)

        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            let errText = String(data: data.prefix(200), encoding: .utf8) ?? ""
            throw NSError(domain: "CloudLLM", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "接口返回 \(http.statusCode): \(errText)"])
        }

        let envelope = try JSONDecoder().decode(LLMResponseEnvelope.self, from: data)
        guard let rawContent = envelope.choices?.first?.message?.content else {
            throw NSError(domain: "CloudLLM", code: -2, userInfo: [NSLocalizedDescriptionKey: "模型未返回内容"])
        }

        let cleanJson = stripFences(rawContent)
        guard let jsonData = cleanJson.data(using: .utf8) else {
            throw NSError(domain: "CloudLLM", code: -3, userInfo: [NSLocalizedDescriptionKey: "JSON 解码失败"])
        }
        let payload = try JSONDecoder().decode(ExtractedPayload.self, from: jsonData)
        let rawItems = payload.items ?? payload.events ?? []
        return rawItems.map { convertRawItem($0, modelName: model, fallbackDate: now) }
    }

    private func convertRawItem(_ raw: RawItem, modelName: String, fallbackDate: Date) -> PlannedItem {
        let kind: PlannedKind = (raw.kind == "reminder") ? .reminder : .event
        let isAllDay = raw.allDay ?? false
        let start = combine(dateStr: raw.date, timeStr: isAllDay ? "09:00" : (raw.startTime ?? "09:00")) ?? fallbackDate
        var end = combine(dateStr: raw.endDate ?? raw.date, timeStr: isAllDay ? "10:00" : (raw.endTime ?? "10:00"))
            ?? start.addingTimeInterval(kind == .reminder ? 1800 : 3600)
        if end <= start { end = start.addingTimeInterval(kind == .reminder ? 1800 : 3600) }

        let prio: PlannedPriority
        switch raw.priority?.lowercased() {
        case "high": prio = .high
        case "medium": prio = .medium
        case "low": prio = .low
        default: prio = .none
        }

        return PlannedItem(
            kind: kind,
            title: String((raw.title ?? "未命名事项").prefix(44)),
            startDate: start,
            endDate: end,
            isAllDay: isAllDay,
            location: raw.location ?? "",
            urlString: raw.url ?? "",
            notes: raw.notes ?? "",
            priority: prio,
            engineTag: "AI · \(modelName)"
        )
    }

    private func combine(dateStr: String?, timeStr: String) -> Date? {
        guard let d = dateStr, !d.isEmpty else { return nil }
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd HH:mm"
        return fmt.date(from: "\(d) \(timeStr)")
    }

    private func stripFences(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if let start = t.firstIndex(of: "{"), let end = t.lastIndex(of: "}") {
            t = String(t[start...end])
        }
        return t
    }

    private func firstCapture(in text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let ns = text as NSString
        guard let m = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              m.numberOfRanges >= 2 else { return nil }
        return ns.substring(with: m.range(at: 1))
    }
}
