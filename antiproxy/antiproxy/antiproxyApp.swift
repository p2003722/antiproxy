//
//  antiproxyApp.swift
//  antiproxy
//
//  Created by 蒜香飞行矮堇瓜 on 2026/12/3.
//

import SwiftUI

@main
struct antiproxyApp: App {
    @State private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            MainWorkspaceView(appState: appState)
        }
    }
}
