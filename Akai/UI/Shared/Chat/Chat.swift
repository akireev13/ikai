//
//  MainView.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 09/12/2023.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import SwiftUI

struct Chat: View {
    var accountStore: AccountStore
    var conversationStore: ConversationStore
    var appStore: AppStore
    @State var showMenu = Chat.startsWithMenu
#if os(iOS)
    @State private var push = PushCenter.shared
#endif

    private static var startsWithMenu: Bool {
#if DEBUG
        return DemoMode.screen == "sidebar" || UserDefaults.standard.bool(forKey: "AkaiShowSidebar")
#else
        return false
#endif
    }

    func toggleMenu() {
        showMenu.toggle()
    }

    func onConversationTap(_ conversation: Conversation) {
        Task {
            await conversationStore.selectConversation(conversation)
        }
        showMenu = false
    }

    func openProject(_ project: HubProject) {
        conversationStore.openProject(project.id)
        showMenu = false
#if os(iOS)
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
#endif
    }

    func newConversation() {
        conversationStore.newConversation()
        showMenu = false
#if os(iOS)
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
#endif
    }

    var body: some View {
        Group {
#if os(macOS) || os(visionOS)
            ChatView(
                accountStore: accountStore,
                conversationStore: conversationStore,
                appStore: appStore,
                onNewConversationTap: newConversation,
                onConversationTap: onConversationTap,
                onProjectTap: openProject
            )
#else
            SideBarStack(showSidebar: $showMenu, sidebar: {
                SidebarView(
                    conversationStore: conversationStore,
                    accountStore: accountStore,
                    onConversationTap: onConversationTap,
                    onNewConversationTap: newConversation,
                    onProjectTap: openProject
                )
            }) {
                ChatView(
                    accountStore: accountStore,
                    conversationStore: conversationStore,
                    appStore: appStore,
                    onMenuTap: toggleMenu,
                    onNewConversationTap: newConversation
                )
            }
            .ignoresSafeArea()
#endif
        }
#if os(iOS)
        .onChange(of: push.openRequest) { _, id in
            openRequested(id)
        }
        .onAppear {
            openRequested(push.openRequest)
        }
#endif
    }

#if os(iOS)
    private func openRequested(_ id: String?) {
        guard let id else { return }
        push.openRequest = nil
        onConversationTap(conversationStore.conversation(id) ?? Conversation(id: id, title: ""))
    }
#endif
}
