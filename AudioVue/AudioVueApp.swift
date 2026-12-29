import SwiftUI

@main
struct AudioVueApp: App {
    @State private var system = SonosSystem()
    @State private var account = SonosAccount()
    @State private var sources = SavedSources()
    @State private var volumePresets = VolumePresets()
    @State private var pro = ProStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                // Inside the .environment(...) lines below, so it can see SavedSources.
                .modifier(SourcesImportModifier())
                .environment(system)
                .environment(account)
                .environment(sources)
                .environment(volumePresets)
                .environment(pro)
                .task { system.start() }
                .task { await pro.start() }
        }
        .onChange(of: scenePhase) { _, phase in
            // Leaving the app: refresh the widgets so they show what's playing now.
            if phase == .background { WidgetBridge.reload() }
        }
    }
}
