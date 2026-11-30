import Foundation
import EventKit

/// 苹果原装日历 & 提醒事项直连管理器（EventKit）
/// 供宿主 App、Share Extension（共享扩展）及 Siri AppIntents 共同复用
@MainActor
final class EventKitManager: ObservableObject {
    static let shared = EventKitManager()

    let store = EKEventStore()

    @Published var calendarAuthorized = false
    @Published var remindersAuthorized = false
    @Published var writableCalendars: [EKCalendar] = []
    @Published var writableReminderLists: [EKCalendar] = []
    @Published var recentEvents: [EKEvent] = []

    func checkAndRequestPermissions() async {
        let calStatus = EKEventStore.authorizationStatus(for: .event)
        if calStatus == .fullAccess || calStatus == .authorized {
            calendarAuthorized = true
        } else {
            calendarAuthorized = (try? await store.requestFullAccessToEvents()) ?? false
        }

        let remStatus = EKEventStore.authorizationStatus(for: .reminder)
        if remStatus == .fullAccess || remStatus == .authorized {
            remindersAuthorized = true
        } else {
            remindersAuthorized = (try? await store.requestFullAccessToReminders()) ?? false
        }

        refreshCalendarsAndEvents()
    }

    func refreshCalendarsAndEvents(around anchor: Date = Date()) {
        if calendarAuthorized {
            writableCalendars = store.calendars(for: .event).filter { $0.allowsContentModifications }
            let cal = Calendar.current
            let start = cal.date(byAdding: .day, value: -7, to: anchor) ?? anchor
            let end = cal.date(byAdding: .day, value: 45, to: anchor) ?? anchor
            let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
            recentEvents = store.events(matching: predicate).sorted { $0.startDate < $1.startDate }
        }
        if remindersAuthorized {
            writableReminderLists = store.calendars(for: .reminder).filter { $0.allowsContentModifications }
        }
    }

    /// 检测冲突（同时对比系统苹果日历已有日程 + 同批次其他候选日程）并推荐空闲时段
    func enrichWithConflictsAndSlots(_ items: [PlannedItem]) -> [PlannedItem] {
        var result = items
        for i in result.indices {
            result[i].conflicts = []
            result[i].suggestions = []
            guard result[i].selected, result[i].kind == .event, !result[i].isAllDay else { continue }

            let s = result[i].startDate
            let e = result[i].endDate

            var conflicts: [ScheduleConflict] = recentEvents
                .filter { !$0.isAllDay && s < $0.endDate && e > $0.startDate }
                .map { ScheduleConflict(title: $0.title ?? "已有日程", startDate: $0.startDate, endDate: $0.endDate) }

            for j in result.indices where j != i && result[j].selected && result[j].kind == .event && !result[j].isAllDay {
                if s < result[j].endDate && e > result[j].startDate {
                    conflicts.append(ScheduleConflict(title: result[j].title, startDate: result[j].startDate, endDate: result[j].endDate))
                }
            }

            result[i].conflicts = conflicts
            if !conflicts.isEmpty {
                result[i].suggestions = suggestFreeSlots(
                    near: s,
                    duration: max(1800, e.timeIntervalSince(s)),
                    peerItems: result,
                    ignoreId: result[i].id
                )
            }
        }
        return result
    }

    func suggestFreeSlots(
        near startDate: Date,
        duration: TimeInterval,
        peerItems: [PlannedItem] = [],
        ignoreId: UUID? = nil
    ) -> [FreeSlotSuggestion] {
        let cal = Calendar.current
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm"
        var suggestions: [FreeSlotSuggestion] = []

        for dayOffset in 0..<3 where suggestions.count < 3 {
            guard let targetDay = cal.date(byAdding: .day, value: dayOffset, to: cal.startOfDay(for: startDate)) else { continue }
            let dayStart = cal.date(bySettingHour: 8, minute: 30, second: 0, of: targetDay) ?? targetDay
            let dayEnd = cal.date(bySettingHour: 21, minute: 30, second: 0, of: targetDay) ?? targetDay
            var cursor = dayOffset == 0 ? max(dayStart, startDate) : dayStart

            while cursor.addingTimeInterval(duration) <= dayEnd && suggestions.count < 3 {
                let candidateEnd = cursor.addingTimeInterval(duration)
                let busySystem = recentEvents.contains { !$0.isAllDay && cursor < $0.endDate && candidateEnd > $0.startDate }
                let busyBatch = peerItems.contains {
                    $0.id != ignoreId && $0.selected && $0.kind == .event && !$0.isAllDay && cursor < $0.endDate && candidateEnd > $0.startDate
                }
                if !busySystem && !busyBatch {
                    let prefix = dayOffset == 0 ? "当天" : (dayOffset == 1 ? "次日" : "\(cal.component(.month, from: targetDay))/\(cal.component(.day, from: targetDay))")
                    suggestions.append(
                        FreeSlotSuggestion(
                            startDate: cursor,
                            endDate: candidateEnd,
                            label: "\(prefix) \(fmt.string(from: cursor))–\(fmt.string(from: candidateEnd))"
                        )
                    )
                    cursor = candidateEnd.addingTimeInterval(1800)
                } else {
                    cursor = cursor.addingTimeInterval(900)
                }
            }
        }
        return suggestions
    }

    /// 一键避开全部时间冲突
    func autoResolveConflicts(_ items: [PlannedItem]) -> [PlannedItem] {
        var working = enrichWithConflictsAndSlots(items)
        for i in working.indices where working[i].selected && working[i].kind == .event && !working[i].isAllDay {
            if !working[i].conflicts.isEmpty {
                let slots = suggestFreeSlots(
                    near: working[i].startDate,
                    duration: max(1800, working[i].endDate.timeIntervalSince(working[i].startDate)),
                    peerItems: working,
                    ignoreId: working[i].id
                )
                if let best = slots.first {
                    working[i].startDate = best.startDate
                    working[i].endDate = best.endDate
                }
            }
        }
        return enrichWithConflictsAndSlots(working)
    }

    /// 直接写入系统原装「苹果日历」与「提醒事项」
    func saveToAppleCalendarAndReminders(_ items: [PlannedItem], settings: PluginSettingsStore) throws -> (events: Int, reminders: Int) {
        let targetCal = writableCalendars.first { $0.calendarIdentifier == settings.targetCalendarId }
            ?? store.defaultCalendarForNewEvents
        let targetRemList = writableReminderLists.first { $0.calendarIdentifier == settings.targetReminderListId }
            ?? store.defaultCalendarForNewReminders()

        var evCount = 0
        var remCount = 0

        for item in items where item.selected {
            if item.kind == .event {
                guard calendarAuthorized, let cal = targetCal else { continue }
                let ev = EKEvent(eventStore: store)
                ev.calendar = cal
                ev.title = item.title
                ev.startDate = item.startDate
                ev.endDate = item.endDate
                ev.isAllDay = item.isAllDay
                ev.location = item.location.isEmpty ? nil : item.location
                if let url = URL(string: item.urlString), !item.urlString.isEmpty {
                    ev.url = url
                }
                ev.notes = item.notes.isEmpty ? nil : item.notes
                if settings.defaultAlertMinutes >= 0 && !item.isAllDay {
                    ev.addAlarm(EKAlarm(relativeOffset: TimeInterval(-settings.defaultAlertMinutes * 60)))
                }
                try store.save(ev, span: .thisEvent)
                evCount += 1
            } else {
                guard remindersAuthorized, let rList = targetRemList else { continue }
                let rem = EKReminder(eventStore: store)
                rem.calendar = rList
                rem.title = item.title
                let noteBody = [item.notes, item.urlString.isEmpty ? "" : "链接：\(item.urlString)"]
                    .filter { !$0.isEmpty }.joined(separator: "\n")
                rem.notes = noteBody.isEmpty ? nil : noteBody
                rem.priority = item.priority.rawValue

                let comps: Set<Calendar.Component> = item.isAllDay
                    ? [.year, .month, .day]
                    : [.year, .month, .day, .hour, .minute]
                rem.dueDateComponents = Calendar.current.dateComponents(comps, from: item.startDate)
                if !item.isAllDay {
                    rem.addAlarm(EKAlarm(absoluteDate: item.startDate))
                }
                try store.save(rem, commit: true)
                remCount += 1
            }
        }

        refreshCalendarsAndEvents()
        return (evCount, remCount)
    }
}
