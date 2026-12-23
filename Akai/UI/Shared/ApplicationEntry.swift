//
//  ApplicationEntry.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 12/02/2024.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import SwiftUI

struct ApplicationEntry: View {
    @AppStorage("colorScheme") private var colorScheme: AppColorScheme = .system
    @Environment(\.scenePhase) private var scenePhase
    @State private var accountStore = AccountStore.shared
    @State private var conversationStore = ConversationStore.shared
    @State private var appStore = AppStore.shared
    @State private var pairingError: String?
    @State private var linkPairing: (server: URL, invite: String?, code: String?)?
#if os(macOS)
    @Environment(\.openWindow) private var openWindow
#endif

    var body: some View {
        VStack {
            if accountStore.isSignedIn {
                switch appStore.appState {
                case .chat:
                    Chat(accountStore: accountStore, conversationStore: conversationStore, appStore: appStore)
                case .voice:
                    Voice(conversationStore: conversationStore, appStore: appStore)
                }
            } else {
                SignInView()
            }
        }
        .task {
            WatchLink.shared.activate()
#if os(macOS)
            MacAccess.shared.start()
#endif
            guard accountStore.isSignedIn else { return }
            let account = accountStore
            let chats = conversationStore
            async let me: () = account.refresh(freshLimits: true)
            async let list: () = chats.loadConversations()
            _ = await (me, list)
            await PushCenter.shared.start()
#if DEBUG
            await chats.openRequestedChat()
            PerfHook.start()
            if BrowserHook.isOn {
                try? await Task.sleep(for: .seconds(1))
                BrowserHook.start()
            }
#endif
        }
#if os(macOS)
        .onChange(of: accountStore.credentials) { _, _ in
            MacAccess.shared.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            conversationStore.pauseSoon()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            conversationStore.resumeIfPaused()
        }
#endif
        .onChange(of: scenePhase) { _, phase in
            conversationStore.visible = phase != .background
            if phase == .background {
                conversationStore.stopListening()
                conversationStore.pauseFollowing()
#if os(iOS)
                HomeWidget.reload()
#else
                Task {
                    await conversationStore.loadConversations()
                }
#endif
            }
            guard phase == .active, accountStore.isSignedIn else { return }
            Task {
                await accountStore.refresh(freshLimits: true)
                await accountStore.refreshClaude()
                await conversationStore.loadConversations()
                await PushCenter.shared.start()
            }
            conversationStore.resumeIfNeeded()
            appStore.checkNow()
            BrowserSession.shared.revive()
        }
#if DEBUG && os(iOS)
        .overlay {
            if ActivityDemo.isOn {
                ActivityDemoView()
            } else if WidgetDemo.isOn {
                WidgetDemoView()
            }
        }
        .task {
            ActivityDemo.start()
        }
#endif
#if DEBUG && os(macOS)
        .overlay {
            if DockDemo.isOn {
                DockDemoView()
            }
        }
#endif
        .onOpenURL { url in
#if os(iOS)
            if let session = Self.chatLink(url) {
                PushCenter.shared.open(session)
                return
            }
#endif
            guard !accountStore.isSignedIn, let target = SignInView.pairingTarget(from: url.absoluteString) else { return }
            linkPairing = target
        }
        .alert(String(localized: "Connect to this server?"), isPresented: Binding(get: { linkPairing != nil }, set: { if !$0 { linkPairing = nil } }), presenting: linkPairing) { target in
            Button("Connect") {
                pairByLink(target)
            }
            Button("Cancel", role: .cancel) {}
        } message: { target in
            Text(SignInView.confirmation(for: target.server))
        }
        .alert(String(localized: "Could not sign in"), isPresented: Binding(get: { pairingError != nil }, set: { if !$0 { pairingError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(pairingError ?? "")
        }
        .alert(String(localized: "Couldn't change the chat"), isPresented: Binding(get: { conversationStore.chatFailure != nil }, set: { if !$0 { conversationStore.chatFailure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(conversationStore.chatFailure ?? "")
        }
        .environment(\.openURL, OpenURLAction { url in
            Browser.handle(url)
        })
#if os(macOS)
        .onAppear {
            Browser.openWindow = openWindow
        }
#endif
        .preferredColorScheme(colorScheme.toiOSFormat)
    }

#if os(iOS)
    static func chatLink(_ url: URL) -> String? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == "ikai", parts.host?.lowercased() == "chat",
              let id = parts.queryItems?.first(where: { $0.name == "id" })?.value,
              !id.isEmpty, id.count <= 128,
              id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }) else { return nil }
        return id
    }
#endif

    private func pairByLink(_ target: (server: URL, invite: String?, code: String?)) {
        guard !accountStore.isSignedIn else { return }
        Task {
            do {
                try await accountStore.pair(server: target.server, code: target.code, invite: target.invite)
            } catch {
                pairingError = error.localizedDescription
            }
        }
    }
}
