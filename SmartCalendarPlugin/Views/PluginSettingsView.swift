import SwiftUI
import EventKit

/// 插件配置页：管理苹果日历/提醒权限、默认写入日历、大模型 API Key 与默认提醒时间
struct PluginSettingsView: View {
    @EnvironmentObject var eventKit: EventKitManager
    @EnvironmentObject var settings: PluginSettingsStore

    @State private var testStatus = ""
    @State private var isTesting = false

    private let presets: [(name: String, base: String, model: String)] = [
        ("DeepSeek", "https://api.deepseek.com/v1", "deepseek-chat"),
        ("OpenAI", "https://api.openai.com/v1", "gpt-4o-mini"),
        ("Kimi", "https://api.moonshot.cn/v1", "moonshot-v1-8k"),
        ("通义千问", "https://dashscope.aliyuncs.com/compatible-mode/v1", "qwen-plus")
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section("系统苹果日历与提醒权限") {
                    HStack {
                        Label("苹果日历", systemImage: "calendar")
                        Spacer()
                        Text(eventKit.calendarAuthorized ? "已授权" : "未授权")
                            .foregroundStyle(eventKit.calendarAuthorized ? .green : .red)
                    }
                    HStack {
                        Label("提醒事项", systemImage: "checklist")
                        Spacer()
                        Text(eventKit.remindersAuthorized ? "已授权" : "未授权")
                            .foregroundStyle(eventKit.remindersAuthorized ? .green : .red)
                    }
                    if !eventKit.calendarAuthorized || !eventKit.remindersAuthorized {
                        Button("立即申请完整权限") {
                            Task { await eventKit.checkAndRequestPermissions() }
                        }
                    }
                }

                Section("写入目标设置") {
                    if !eventKit.writableCalendars.isEmpty {
                        Picker("默认写入日历", selection: $settings.targetCalendarId) {
                            Text("系统默认日历").tag("")
                            ForEach(eventKit.writableCalendars, id: \.calendarIdentifier) { cal in
                                Text(cal.title).tag(cal.calendarIdentifier)
                            }
                        }
                    }
                    if !eventKit.writableReminderLists.isEmpty {
                        Picker("默认提醒清单", selection: $settings.targetReminderListId) {
                            Text("系统默认清单").tag("")
                            ForEach(eventKit.writableReminderLists, id: \.calendarIdentifier) { list in
                                Text(list.title).tag(list.calendarIdentifier)
                            }
                        }
                    }
                    Picker("日程默认提前提醒", selection: $settings.defaultAlertMinutes) {
                        Text("不提醒").tag(-1)
                        Text("日程发生时").tag(0)
                        Text("提前 5 分钟").tag(5)
                        Text("提前 15 分钟").tag(15)
                        Text("提前 30 分钟").tag(30)
                        Text("提前 1 小时").tag(60)
                    }
                }

                Section("智能解析引擎") {
                    Picker("解析策略", selection: $settings.enginePreference) {
                        ForEach(ParseEnginePreference.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    Toggle("分享链接时自动抓取网页标题", isOn: $settings.fetchSharedUrls)
                }

                if settings.enginePreference == .auto {
                    Section("大模型 API（可选 · 不填自动走 Apple 端侧离线识别）") {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(presets, id: \.name) { p in
                                    Button(p.name) {
                                        settings.apiBaseUrl = p.base
                                        settings.modelName = p.model
                                    }
                                    .buttonStyle(.bordered)
                                    .font(.caption)
                                }
                            }
                        }
                        TextField("API 地址", text: $settings.apiBaseUrl)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("模型名称", text: $settings.modelName)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        SecureField("API Key (sk-...)", text: $settings.apiKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()

                        Button {
                            Task { await testConnection() }
                        } label: {
                            HStack {
                                if isTesting { ProgressView() }
                                Text(isTesting ? "正在测试模型连接…" : "测试大模型连接")
                            }
                        }
                        .disabled(isTesting || settings.apiKey.isEmpty)

                        if !testStatus.isEmpty {
                            Text(testStatus)
                                .font(.caption)
                                .foregroundStyle(testStatus.hasPrefix("✓") ? .green : .red)
                        }
                    }
                }
            }
            .navigationTitle("插件配置")
        }
    }

    @MainActor
    private func testConnection() async {
        isTesting = true
        testStatus = ""
        do {
            let items = try await CloudLLMParser.shared.parse(
                text: "明天下午3点开项目周会，周五18:00前提交周报。",
                pageContext: nil,
                baseUrl: settings.apiBaseUrl,
                model: settings.modelName,
                apiKey: settings.apiKey
            )
            testStatus = "✓ 连接成功，识别出 \(items.count) 条测试事项！"
        } catch {
            testStatus = "✕ 测试失败：\(error.localizedDescription)"
        }
        isTesting = false
    }
}
