import Foundation

enum PlannedKind: String, Codable, CaseIterable, Identifiable {
    case event
    case reminder

    var id: String { rawValue }
    var displayName: String { self == .event ? "日程" : "提醒" }
}

enum PlannedPriority: Int, Codable, CaseIterable, Identifiable {
    case none = 0
    case low = 9
    case medium = 5
    case high = 1

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .none: return "无"
        case .low: return "低 (!)"
        case .medium: return "中 (!!)"
        case .high: return "高 (!!!)"
        }
    }
}

enum ParseEnginePreference: String, Codable, CaseIterable, Identifiable {
    case auto = "auto"
    case appleOnly = "apple_only"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .auto: return "智能混合（优先大模型，离线切 Apple 端侧）"
        case .appleOnly: return "仅 Apple / Siri 端侧离线识别"
        }
    }
}

struct ScheduleConflict: Identifiable, Hashable {
    let id = UUID()
    let title: String
    let startDate: Date
    let endDate: Date
}

struct FreeSlotSuggestion: Identifiable, Hashable {
    let id = UUID()
    let startDate: Date
    let endDate: Date
    let label: String
}

struct PlannedItem: Identifiable, Hashable {
    var id = UUID()
    var kind: PlannedKind
    var title: String
    var startDate: Date
    var endDate: Date
    var isAllDay: Bool = false
    var location: String = ""
    var urlString: String = ""
    var notes: String = ""
    var priority: PlannedPriority = .none
    var selected: Bool = true
    var engineTag: String = "Apple 端侧"
    var conflicts: [ScheduleConflict] = []
    var suggestions: [FreeSlotSuggestion] = []
}

struct PlanningOutcome {
    var items: [PlannedItem]
    var engineUsed: String
    var notice: String
}
