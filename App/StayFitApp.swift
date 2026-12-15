import CloudKit
import SwiftData
import SwiftUI
import UserNotifications

@main
struct StayFitApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store: TrainingStore
    @State private var friends: Friends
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
        let f = Friends()
        _friends = State(initialValue: f)
        AppDelegate.friends = f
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
    @MainActor static var friends: Friends?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        // Friend request notifications come from CloudKit through push.
        if UserDefaults.standard.bool(forKey: "friends.sharing") { application.registerForRemoteNotifications() }
        return true
    }

    private static func isFriendsPush(_ notification: UNNotification) -> Bool {
        CKNotification(fromRemoteNotificationDictionary: notification.request.content.userInfo) != nil
    }

    // Tapping a reminder opens the Today tab; a friend request opens Friends.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let friendsPush = Self.isFriendsPush(response.notification)
        await MainActor.run {
            if friendsPush {
                AppDelegate.store?.selectedTab = .friends
                Task { await AppDelegate.friends?.refresh() }
            } else {
                AppDelegate.store?.selectedTab = .today
                AppDelegate.store?.refresh()
            }
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        if Self.isFriendsPush(notification) {
            // The app is open: refresh, and the in-app banner says who it was.
            await MainActor.run { Task { await AppDelegate.friends?.refresh() } }
            return []
        }
        return [.banner, .sound]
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
                .badge(friends.incoming.count)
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
            // gymless:// is current; stayfit:// links from older invites still work.
            guard url.scheme == "gymless" || url.scheme == "stayfit" else { return }
            // gymless://add/CODE opens Friends and redeems the code.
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
        .onChange(of: friends.newRequestNames) { _, names in
            guard !names.isEmpty else { return }
            let text = names.count == 1 ? "\(names[0]) sent you a friend request" : "\(names.count) new friend requests"
            withAnimation(.spring) { store.banners.append(Banner(symbol: "person.badge.plus", text: text)) }
            friends.newRequestNames = []
        }
        .onChange(of: friends.newAcceptedNames) { _, names in
            guard !names.isEmpty else { return }
            let text = names.count == 1 ? "\(names[0]) accepted your friend request" : "\(names.count) friend requests accepted"
            withAnimation(.spring) { store.banners.append(Banner(symbol: "person.2.fill", text: text)) }
            friends.newAcceptedNames = []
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
