//
//  BorderCollieApp.swift
//  BorderCollie
//
//  Created by Mason on 7/2/26.
//

import BorderCollieSessions
import SwiftUI

@main
struct BorderCollieApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    @ObservedObject private var orca = SessionMonitor.orca
    @ObservedObject private var claude = SessionMonitor.claude
    @ObservedObject private var codex = SessionMonitor.codex
    @ObservedObject private var quota = QuotaMonitor.shared

    private var dog: MenuDog {
        .pose(boards: [orca.board, claude.board, codex.board], lowQuota: quota.hasLowQuota)
    }

    var body: some Scene {
        Window("BorderCollie", id: AppDelegate.mainWindowID) {
            ContentView()
        }
        // One size contract for the whole window. Previously each detail view
        // declared its own `minWidth` (900, 980, 520), so selecting a sidebar
        // item rewrote the window's minimum size.
        .defaultSize(width: 1_100, height: 740)
        .windowResizability(.contentMinSize)

        MenuBarExtra {
            AgentUsageMenuBarView(orca: orca, claude: claude, codex: codex)
        } label: {
            Image(nsImage: dog.icon)
                .accessibilityLabel(Text(dog.label, tableName: "Sessions"))
        }
        .menuBarExtraStyle(.window)
    }
}
