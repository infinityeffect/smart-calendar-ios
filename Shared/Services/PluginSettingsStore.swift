import Foundation

/// 共享插件设置存储
/// - 如果工程配置了 App Group（付费开发者账号），自动在宿主 App 与 Share Extension 之间共享配置；
/// - 未配 App Group（免费 Apple ID 侧载）时优雅回退至 UserDefaults.standard，保证零签名报错。
final class PluginSettingsStore: ObservableObject {
    static let shared = PluginSettingsStore()
    static let appGroupId = "group.com.smartcalendar.plugin"

    private let defaults: UserDefaults

    @Published var enginePreference: ParseEnginePreference {
        didSet { defaults.set(enginePreference.rawValue, forKey: Keys.enginePreference) }
    }
    @Published var apiBaseUrl: String {
        didSet { defaults.set(apiBaseUrl, forKey: Keys.apiBaseUrl) }
    }
    @Published var modelName: String {
        didSet { defaults.set(modelName, forKey: Keys.modelName) }
    }
    @Published var apiKey: String {
        didSet { defaults.set(apiKey, forKey: Keys.apiKey) }
    }
    @Published var fetchSharedUrls: Bool {
        didSet { defaults.set(fetchSharedUrls, forKey: Keys.fetchSharedUrls) }
    }
    @Published var defaultAlertMinutes: Int {
        didSet { defaults.set(defaultAlertMinutes, forKey: Keys.defaultAlertMinutes) }
    }
    @Published var targetCalendarId: String {
        didSet { defaults.set(targetCalendarId, forKey: Keys.targetCalendarId) }
    }
    @Published var targetReminderListId: String {
        didSet { defaults.set(targetReminderListId, forKey: Keys.targetReminderListId) }
    }

    private enum Keys {
        static let enginePreference = "scp_engine_pref"
        static let apiBaseUrl = "scp_api_base_url"
        static let modelName = "scp_model_name"
        static let apiKey = "scp_api_key"
        static let fetchSharedUrls = "scp_fetch_urls"
        static let defaultAlertMinutes = "scp_alert_mins"
        static let targetCalendarId = "scp_target_cal_id"
        static let targetReminderListId = "scp_target_rem_id"
    }

    var canUseCloudLLM: Bool {
        enginePreference == .auto &&
        !apiBaseUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !modelName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private init() {
        let suite = UserDefaults(suiteName: Self.appGroupId) ?? .standard
        self.defaults = suite

        let prefRaw = suite.string(forKey: Keys.enginePreference) ?? ParseEnginePreference.auto.rawValue
        self.enginePreference = ParseEnginePreference(rawValue: prefRaw) ?? .auto
        self.apiBaseUrl = suite.string(forKey: Keys.apiBaseUrl) ?? "https://api.deepseek.com/v1"
        self.modelName = suite.string(forKey: Keys.modelName) ?? "deepseek-chat"
        self.apiKey = suite.string(forKey: Keys.apiKey) ?? ""
        self.fetchSharedUrls = suite.object(forKey: Keys.fetchSharedUrls) as? Bool ?? true
        self.defaultAlertMinutes = suite.object(forKey: Keys.defaultAlertMinutes) as? Int ?? 15
        self.targetCalendarId = suite.string(forKey: Keys.targetCalendarId) ?? ""
        self.targetReminderListId = suite.string(forKey: Keys.targetReminderListId) ?? ""
    }

    func reloadFromDisk() {
        let prefRaw = defaults.string(forKey: Keys.enginePreference) ?? ParseEnginePreference.auto.rawValue
        enginePreference = ParseEnginePreference(rawValue: prefRaw) ?? .auto
        apiBaseUrl = defaults.string(forKey: Keys.apiBaseUrl) ?? "https://api.deepseek.com/v1"
        modelName = defaults.string(forKey: Keys.modelName) ?? "deepseek-chat"
        apiKey = defaults.string(forKey: Keys.apiKey) ?? ""
        fetchSharedUrls = defaults.object(forKey: Keys.fetchSharedUrls) as? Bool ?? true
        defaultAlertMinutes = defaults.object(forKey: Keys.defaultAlertMinutes) as? Int ?? 15
        targetCalendarId = defaults.string(forKey: Keys.targetCalendarId) ?? ""
        targetReminderListId = defaults.string(forKey: Keys.targetReminderListId) ?? ""
    }
}
