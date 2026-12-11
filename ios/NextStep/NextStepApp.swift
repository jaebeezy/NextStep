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
    @Environment(ApplicationDraftStore.self) private var addDraft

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
        // The unsaved draft goes only on a real sign-out, from signed in, so a
        // passing signed-out state while a session restores can't lose it.
        .onChange(of: auth.state) { old, state in
            guard state == .signedOut else { return }
            try? store.clear()
            if case .signedIn = old { addDraft.discard() }
        }
    }
}

#Preview("Signed in") {
    RootView().dependencies(.preview())
}

#Preview("Signed out") {
    RootView().dependencies(.preview(signedIn: false))
}
