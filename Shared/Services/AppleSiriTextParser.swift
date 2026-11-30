import Foundation

/// Apple / Siri 端侧文本识别引擎（零网络、零 Key 开箱即用）
/// 使用与 iOS Siri 建议同源的 NSDataDetector 识别日期/时间/链接/地址，
/// 并融合腾讯会议/飞书/钉钉/Zoom 邀请模板及中文多段通知拆分规则。
final class AppleSiriTextParser {
    static let shared = AppleSiriTextParser()

    private let detector: NSDataDetector? = {
        let types: NSTextCheckingResult.CheckingType = [.date, .link, .address]
        return try? NSDataDetector(types: types.rawValue)
    }()

    func parse(text rawText: String, referenceDate: Date = Date()) -> [PlannedItem] {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var results: [PlannedItem] = []
        let blocks = splitSemanticBlocks(trimmed)

        for block in blocks {
            if let meeting = parseMeetingInviteBlock(block, referenceDate: referenceDate) {
                results.append(meeting)
                continue
            }
            results.append(contentsOf: parseGeneralBlock(block, referenceDate: referenceDate))
        }

        if results.isEmpty {
            let start = nextRoundedHour(from: referenceDate)
            results.append(
                PlannedItem(
                    kind: detectIsReminder(trimmed) ? .reminder : .event,
                    title: cleanTitle(trimmed, removing: []),
                    startDate: start,
                    endDate: start.addingTimeInterval(3600),
                    urlString: extractFirstURL(in: trimmed) ?? "",
                    notes: String(trimmed.prefix(240)),
                    priority: detectPriority(trimmed),
                    engineTag: "Apple 端侧"
                )
            )
        }
        return results
    }

    // MARK: - 腾讯会议 / 飞书 / 钉钉 / Zoom

    private func parseMeetingInviteBlock(_ block: String, referenceDate: Date) -> PlannedItem? {
        let lower = block.lowercased()
        let platform: String?
        if lower.contains("meeting.tencent.com") || block.contains("腾讯会议") {
            platform = "腾讯会议"
        } else if lower.contains("feishu.cn") || block.contains("飞书会议") {
            platform = "飞书会议"
        } else if lower.contains("dingtalk") || block.contains("钉钉会议") {
            platform = "钉钉会议"
        } else if lower.contains("zoom.us/j/") {
            platform = "Zoom 会议"
        } else {
            platform = nil
        }

        guard let platformName = platform else { return nil }

        let topic = firstCapture(in: block, pattern: "(?:会议主题|主题|Topic)\\s*[:：]\\s*([^\\n]+)")
        let meetingNo = firstCapture(in: block, pattern: "(?:#腾讯会议|会议\\s*ID|会议号|Meeting ID)\\s*[:：]?\\s*([\\d\\-\\s]{7,20})")?
            .replacingOccurrences(of: " ", with: "")
        let passcode = firstCapture(in: block, pattern: "(?:会议密码|密码|Passcode)\\s*[:：]\\s*([A-Za-z0-9]+)")
        let host = firstCapture(in: block, pattern: "^([^\\n]{1,18})\\s*邀请您参加")
        let link = extractFirstURL(in: block) ?? ""

        let (start, end, isAllDay) = extractDateInterval(block, referenceDate: referenceDate)
        let title = topic ?? (host.map { "\($0)的\(platformName)" } ?? platformName)

        var notes: [String] = []
        if let h = host { notes.append("发起人：\(h)") }
        if let no = meetingNo { notes.append("会议号：\(no)") }
        if let pwd = passcode { notes.append("入会密码：\(pwd)") }
        if !link.isEmpty { notes.append("入会链接：\(link)") }

        return PlannedItem(
            kind: .event,
            title: String(title.prefix(40)),
            startDate: start,
            endDate: end,
            isAllDay: isAllDay,
            location: meetingNo.map { "\(platformName) \($0)" } ?? platformName,
            urlString: link,
            notes: notes.joined(separator: "\n"),
            priority: .medium,
            engineTag: "腾讯会议识别"
        )
    }

    // MARK: - 多段通用通知

    private func parseGeneralBlock(_ block: String, referenceDate: Date) -> [PlannedItem] {
        if block.range(of: "(?:主题|活动|名称)\\s*[:：]", options: .regularExpression) != nil,
           block.range(of: "(?:时间|日期)\\s*[:：]", options: .regularExpression) != nil {
            return [buildItem(from: block, referenceDate: referenceDate)]
        }

        let segments = block
            .components(separatedBy: CharacterSet(charactersIn: "。；;\n"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var items: [PlannedItem] = []
        for seg in segments where hasDateOrTimeSignal(seg) {
            items.append(buildItem(from: seg, referenceDate: referenceDate))
        }
        return items
    }

    private func buildItem(from text: String, referenceDate: Date) -> PlannedItem {
        let isReminder = detectIsReminder(text)
        let (start, end, isAllDay) = extractDateInterval(text, referenceDate: referenceDate)
        let link = extractFirstURL(in: text) ?? ""
        let location = extractLocation(in: text)
        let explicitTitle = firstCapture(in: text, pattern: "(?:主题|活动|名称|标题)\\s*[:：]\\s*([^\\n]+)")
        let title = explicitTitle ?? cleanTitle(text, removing: [location, link])

        return PlannedItem(
            kind: isReminder ? .reminder : .event,
            title: String(title.prefix(36)),
            startDate: start,
            endDate: isReminder ? start.addingTimeInterval(1800) : end,
            isAllDay: isAllDay,
            location: location,
            urlString: link,
            notes: String(text.prefix(240)),
            priority: detectPriority(text),
            engineTag: "Apple 端侧"
        )
    }

    private func extractDateInterval(_ text: String, referenceDate: Date) -> (Date, Date, Bool) {
        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        let explicitRange = matchTimeRange(in: text)

        var detectedDate: Date?
        var detectedDuration: TimeInterval = 0

        if let matches = detector?.matches(in: text, options: [], range: fullRange) {
            for m in matches where m.resultType == .date {
                if let d = m.date {
                    detectedDate = d
                    detectedDuration = m.duration
                    break
                }
            }
        }

        let cal = Calendar.current
        let baseDay = detectedDate ?? parseChineseRelativeDate(in: text, referenceDate: referenceDate) ?? referenceDate

        if let (sh, sm, eh, em) = explicitRange {
            let start = cal.date(bySettingHour: sh, minute: sm, second: 0, of: baseDay) ?? baseDay
            var end = cal.date(bySettingHour: eh, minute: em, second: 0, of: baseDay) ?? start.addingTimeInterval(3600)
            if end <= start { end = start.addingTimeInterval(3600) }
            return (start, end, false)
        }

        if let d = detectedDate {
            let hasClock = text.range(of: "\\d{1,2}\\s*[:：点时]", options: .regularExpression) != nil
            if !hasClock {
                let dayStart = cal.startOfDay(for: d)
                let dayEnd = detectedDuration >= 86400
                    ? dayStart.addingTimeInterval(detectedDuration)
                    : (cal.date(byAdding: .hour, value: 1, to: dayStart) ?? dayStart)
                return (dayStart, dayEnd, true)
            }
            return (d, d.addingTimeInterval(detectedDuration > 0 ? detectedDuration : 3600), false)
        }

        let start = nextRoundedHour(from: baseDay)
        return (start, start.addingTimeInterval(3600), false)
    }

    private func splitSemanticBlocks(_ text: String) -> [String] {
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private func hasDateOrTimeSignal(_ text: String) -> Bool {
        let nsText = text as NSString
        let range = NSRange(location: 0, length: nsText.length)
        if let matches = detector?.matches(in: text, options: [], range: range),
           matches.contains(where: { $0.resultType == .date }) {
            return true
        }
        return text.range(
            of: "今天|明天|后天|大后天|本周|下周|周[一二三四五六日天]|星期[一二三四五六日天]|\\d{1,2}月\\d{1,2}|\\d{1,2}[:：]\\d{2}",
            options: .regularExpression
        ) != nil
    }

    private func detectIsReminder(_ text: String) -> Bool {
        text.range(
            of: "截止|截至|deadline|ddl|前提交|之前提交|前交|交作业|报名截止|前完成|记得|务必|问卷|缴费",
            options: [.regularExpression, .caseInsensitive]
        ) != nil
    }

    private func detectPriority(_ text: String) -> PlannedPriority {
        if text.range(of: "紧急|务必|逾期|考试|答辩|ddl", options: [.regularExpression, .caseInsensitive]) != nil {
            return .high
        }
        if text.range(of: "重要|评审|截止|面试", options: .regularExpression) != nil {
            return .medium
        }
        return .none
    }

    func extractFirstURL(in text: String) -> String? {
        let nsText = text as NSString
        let range = NSRange(location: 0, length: nsText.length)
        return detector?.matches(in: text, options: [], range: range)
            .first(where: { $0.resultType == .link })?.url?.absoluteString
    }

    private func extractLocation(in text: String) -> String {
        if let explicit = firstCapture(in: text, pattern: "(?:地点|地址|会议室|教室|场地)\\s*[:：]\\s*([^\\n，。；;]{2,32})") {
            return explicit
        }
        if let inline = firstCapture(in: text, pattern: "在\\s*([^，。；;,、\\n]{2,22}?)\\s*(?:召开|举行|举办|集合|进行|上课|开会)") {
            return inline
        }
        let nsText = text as NSString
        let range = NSRange(location: 0, length: nsText.length)
        if let addr = detector?.matches(in: text, options: [], range: range)
            .first(where: { $0.resultType == .address })?.addressComponents {
            return [addr[.street], addr[.city]].compactMap { $0 }.joined(separator: " ")
        }
        return ""
    }

    private func matchTimeRange(in text: String) -> (Int, Int, Int, Int)? {
        guard let regex = try? NSRegularExpression(pattern: "(\\d{1,2})\\s*[:：]\\s*(\\d{2})\\s*(?:-|~|—|－|到|至)\\s*(\\d{1,2})\\s*[:：]\\s*(\\d{2})") else {
            return nil
        }
        let ns = text as NSString
        guard let m = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              m.numberOfRanges == 5 else { return nil }
        let sh = Int(ns.substring(with: m.range(at: 1))) ?? 9
        let sm = Int(ns.substring(with: m.range(at: 2))) ?? 0
        let eh = Int(ns.substring(with: m.range(at: 3))) ?? 10
        let em = Int(ns.substring(with: m.range(at: 4))) ?? 0
        return (min(23, sh), min(59, sm), min(23, eh), min(59, em))
    }

    private func parseChineseRelativeDate(in text: String, referenceDate: Date) -> Date? {
        let cal = Calendar.current
        if text.contains("大后天") { return cal.date(byAdding: .day, value: 3, to: referenceDate) }
        if text.contains("后天") { return cal.date(byAdding: .day, value: 2, to: referenceDate) }
        if text.contains("明天") || text.contains("明日") { return cal.date(byAdding: .day, value: 1, to: referenceDate) }
        if text.contains("今天") || text.contains("今日") { return referenceDate }
        return nil
    }

    private func nextRoundedHour(from date: Date) -> Date {
        let cal = Calendar.current
        let hour = cal.component(.hour, from: date)
        return cal.date(bySettingHour: min(22, hour + 1), minute: 0, second: 0, of: date) ?? date
    }

    private func firstCapture(in text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines, .caseInsensitive]) else {
            return nil
        }
        let ns = text as NSString
        guard let m = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              m.numberOfRanges >= 2 else { return nil }
        return ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func cleanTitle(_ text: String, removing pieces: [String]) -> String {
        var t = text
        for p in pieces where !p.isEmpty {
            t = t.replacingOccurrences(of: p, with: " ")
        }
        let patterns = [
            "https?://[^\\s]+",
            "@所有人|@全体成员|【[^】]*】|各位同学|各位同事|大家好|请注意|重要通知|活动通知",
            "^\\s*\\d+[.、)）]\\s*",
            "(\\d{4}[年\\-/.])?\\d{1,2}[月\\-/.]\\d{1,2}[日号]?",
            "(下下|下|本|这)?(周|星期|礼拜)[一二三四五六日天]",
            "大后天|后天|明天|明日|今天|今日",
            "\\d{1,2}[:：]\\d{2}(\\s*[-~—至到]\\s*\\d{1,2}[:：]\\d{2})?",
            "(上午|下午|晚上|中午|早上|凌晨|全天)",
            "(?:之前|前)(?=(?:提交|交|上传|发送|填写|报名))",
            "(请务必于|请大家|请各位|务必于|务必|在|于)(?=\\s*)"
        ]
        for pat in patterns {
            t = t.replacingOccurrences(of: pat, with: " ", options: .regularExpression)
        }
        t = t.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let head = t.components(separatedBy: CharacterSet(charactersIn: "，。；;！!")).first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? t
        return head.isEmpty ? "智能规划日程" : String(head.prefix(28))
    }
}
