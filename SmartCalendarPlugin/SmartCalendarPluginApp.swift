import SwiftUI

@main
struct SmartCalendarPluginApp: App {
    @StateObject private var eventKit = EventKitManager.shared
    @StateObject private var settings = PluginSettingsStore.shared

    var body: some Scene {
        WindowGroup {
            TabView {
                QuickPlanHomeView()
                    .tabItem {
                        Label("快速规划", systemImage: "sparkles")
                    }

                PluginSettingsView()
                    .tabItem {
                        Label("插件配置", systemImage: "slider.horizontal.3")
                    }
            }
            .environmentObject(eventKit)
            .environmentObject(settings)
            .tint(.blue)
            .task {
                await eventKit.checkAndRequestPermissions()
            }
        }
    }
}
