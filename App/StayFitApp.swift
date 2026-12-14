import SwiftData
import SwiftUI
import UserNotifications

@main
struct StayFitApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store: TrainingStore
    @State private var friends = Friends()
    private let container: ModelContainer

    init() {
        let c = SharedContainer.makeContainer()
        container = c
        #if DEBUG
        if DemoData.isOn { DemoData.seed(c) }
        #endif
        let s = TrainingStore(container: c)
        _store = State(initialValue: s)
        AppDelegate.store = s
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(friends)
                .modelContainer(container)
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    @MainActor static var store: TrainingStore?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    // Tapping a reminder opens the Today tab.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        await MainActor.run {
            AppDelegate.store?.selectedTab = .today
            AppDelegate.store?.refresh()
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}

struct RootView: View {
    @Environment(TrainingStore.self) private var store
    @Environment(Friends.self) private var friends
    @Environment(\.scenePhase) private var scenePhase
    @State private var bannerFeedback = 0

    var body: some View {
        @Bindable var store = store
        TabView(selection: $store.selectedTab) {
            TodayView()
                .tabItem { Label("Today", systemImage: "checklist") }
                .tag(AppTab.today)
            HistoryView()
                .tabItem { Label("History", systemImage: "calendar") }
                .tag(AppTab.history)
            FriendsView()
                .tabItem { Label("Friends", systemImage: "person.2.fill") }
                .tag(AppTab.friends)
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(AppTab.settings)
        }
        .overlay(alignment: .top) { bannerView }
        .overlay {
            if let c = store.celebration {
                CelebrationView(celebration: c) {
                    withAnimation { store.celebration = nil }
                }
                .transition(.opacity)
            }
        }
        .animation(.easeInOut, value: store.celebration)
        .fullScreenCover(isPresented: Binding(get: { !store.prefs.onboarded }, set: { _ in })) {
            OnboardingView()
        }
        .onOpenURL { url in
            guard url.scheme == "stayfit" else { return }
            // stayfit://add/CODE opens Friends and redeems the code.
            if url.host == "add", let code = url.pathComponents.last, code != "/" {
                store.selectedTab = .friends
                friends.pendingRedeem = Friends.normalize(code)
            } else {
                store.selectedTab = .today
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                store.refresh()
                Task { await friends.refresh() }
            }
        }
        .onChange(of: store.revision) { friends.schedulePublish(store: store) }
        .onChange(of: friends.newKudosNames) { _, names in
            guard !names.isEmpty else { return }
            let text = names.count == 1 ? "\(names[0]) gave you kudos" : "\(names.count) friends gave you kudos"
            withAnimation(.spring) { store.banners.append(Banner(symbol: "hands.clap.fill", text: text)) }
            friends.newKudosNames = []
        }
        .task {
            if friends.sharing {
                await friends.checkAccount()
                await friends.publishNow(store: store)
            }
            #if DEBUG
            if !DemoData.isOn { await friends.bootstrapSchema() }
            #endif
        }
        .task {
            // Day rollover check while the app stays open.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                let day = store.engine.logicalDay(for: .now, dayEndsHour: store.prefs.dayEndsHour)
                if day != store.today { store.refresh() }
            }
        }
        .sensoryFeedback(.success, trigger: bannerFeedback)
        .preferredColorScheme(nil)
    }

    @ViewBuilder
    private var bannerView: some View {
        if let banner = store.banners.first, store.celebration == nil {
            HStack(spacing: 10) {
                Image(systemName: banner.symbol).font(.title3).foregroundStyle(.yellow)
                Text(banner.text).font(.subheadline.bold())
            }
            .padding(.horizontal, 18).padding(.vertical, 12)
            .background(.ultraThinMaterial, in: Capsule())
            .shadow(radius: 8)
            .padding(.top, 6)
            .transition(.move(edge: .top).combined(with: .opacity))
            .id(banner.id)
            .onTapGesture { dismissBanner() }
            .task(id: banner.id) {
                bannerFeedback += 1
                try? await Task.sleep(for: .seconds(2.8))
                dismissBanner()
            }
        }
    }

    private func dismissBanner() {
        withAnimation(.spring) {
            if !store.banners.isEmpty { store.banners.removeFirst() }
        }
    }
}
