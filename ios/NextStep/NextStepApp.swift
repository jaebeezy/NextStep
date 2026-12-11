//
//  NextStepApp.swift
//  NextStep
//
//  Created by Jae Young on 12/6/26.
//

import SwiftUI

@main
struct NextStepApp: App {
    /// Built once, here and nowhere else. Nil while unit tests run.
    @State private var dependencies = Self.makeDependencies()

    private static func makeDependencies() -> AppDependencies? {
        if AppDependencies.isRunningUnitTests { return nil }
        #if DEBUG
        // Launch with -PreviewData to run signed in on the sample data, with
        // no network and nothing saved.
        if ProcessInfo.processInfo.arguments.contains("-PreviewData") { return .preview() }
        #endif
        return .live()
    }

    var body: some Scene {
        WindowGroup {
            if let dependencies {
                RootView()
                    .dependencies(dependencies)
                    .task { await dependencies.auth.observe() }
                    // The sign-up confirmation link redirects to nextstep://auth-callback.
                    .onOpenURL { url in Task { await dependencies.auth.handle(url) } }
            }
        }
    }
}

/// Shows sign-in until there is a session, then the tabbed app.
struct RootView: View {
    @Environment(AuthModel.self) private var auth
    @Environment(JobStore.self) private var store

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
        // Signed out: remove this account's data from the screen and the device.
        .onChange(of: auth.state) { _, state in
            if state == .signedOut { try? store.clear() }
        }
    }
}

#Preview("Signed in") {
    RootView().dependencies(.preview())
}

#Preview("Signed out") {
    RootView().dependencies(.preview(signedIn: false))
}
