//
//  NextStepApp.swift
//  NextStep
//
//  Created by Jae Young on 12/6/26.
//

import SwiftUI

@main
struct NextStepApp: App {
    @State private var auth = AuthModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(auth)
                .task { await auth.observe() }
                // The sign-up confirmation link redirects to nextstep://auth-callback.
                .onOpenURL { url in Task { await auth.handle(url) } }
        }
    }
}

/// Shows sign-in until there is a session, then the tabbed app.
struct RootView: View {
    @Environment(AuthModel.self) private var auth

    var body: some View {
        Group {
            switch auth.state {
            case .loading:
                ProgressView()
            case .signedOut:
                SignInView()
            case .signedIn:
                MainTabView()
            }
        }
        .animation(.default, value: auth.state)
        // Signed out: remove this account's data from the device.
        .onChange(of: auth.state) { _, state in
            if state == .signedOut {
                try? CachedApplicationRepository(remote: SupabaseApplicationRemote(),
                                                 container: AppDataStore.shared).clear()
            }
        }
    }
}
