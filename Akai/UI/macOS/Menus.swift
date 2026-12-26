//
//  Menus.swift
//  Enchanted
//
//  Created by Wildan Zulfikar on 24.4.2024.
//

import Foundation
import SwiftUI

#if os(macOS)
struct ShowSettingsKey: FocusedValueKey {
    typealias Value = Binding<Bool>
}

extension FocusedValues {
    var showSettings: Binding<Bool>? {
        get { self[ShowSettingsKey.self] }
        set { self[ShowSettingsKey.self] = newValue }
    }
}

@MainActor
enum MainWindow {
    static var current: NSWindow? {
        NSApp.windows.first { window in
            window.identifier?.rawValue.hasPrefix(AkaiApp.mainWindow + "-") == true && (window.isVisible || window.isMiniaturized)
        }
    }

    static func show(_ openWindow: OpenWindowAction) {
        NSApp.activate(ignoringOtherApps: true)
        guard let window = current else {
            openWindow(id: AkaiApp.mainWindow)
            return
        }
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        window.makeKeyAndOrderFront(nil)
    }
}

struct Menus: Commands {
   @FocusedValue(\.showSettings) var showSettings
   @Environment(\.openWindow) private var openWindow

   var body: some Commands {
       CommandGroup(replacing: .newItem) {
           Button("New Chat") {
               let busy = MainWindow.current?.attachedSheet != nil
               MainWindow.show(openWindow)
               guard !busy, AccountStore.shared.isSignedIn else { return }
               ConversationStore.shared.newConversation()
           }
           .keyboardShortcut("n", modifiers: .command)
       }
       CommandGroup(replacing: .appSettings) {
           Button("Settings…") {
               showSettings?.wrappedValue = true
           }
           .keyboardShortcut(",", modifiers: .command)
       }
  }
}
#endif
