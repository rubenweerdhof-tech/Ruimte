import SwiftUI

@main
struct RuimteApp: App {
    @StateObject private var library = Library()
    @AppStorage("welcomed") private var welcomed = false

    var body: some Scene {
        WindowGroup {
            TabView {
                HomeView().tabItem { Label("Opruimen", systemImage: "sparkles") }
                SwipeHome().tabItem { Label("Swipen", systemImage: "hand.draw") }
                AppsView().tabItem { Label("Apps", systemImage: "square.grid.2x2") }
                MoreView().tabItem { Label("Meer", systemImage: "ellipsis.circle") }
            }
            .tint(.brand)
            .environmentObject(library)
            .alert("Ruimte", isPresented: Binding(
                get: { library.message != nil },
                set: { if !$0 { library.message = nil } })) {
                Button("Oké") {}
            } message: {
                Text(library.message ?? "")
            }
            .sheet(item: $library.celebration) { freed in
                Celebration(bytes: freed.bytes, total: Int64(library.freedBytes))
            }
            .fullScreenCover(isPresented: Binding(get: { !welcomed }, set: { welcomed = !$0 })) {
                Welcome { welcomed = true }
            }
            .task { await Reminders.refreshExpiry() }
        }
    }
}
