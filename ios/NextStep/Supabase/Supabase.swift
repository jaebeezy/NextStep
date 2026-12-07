//
//  Supabase.swift
//  NextStep
//
//  Created by Jae Young on 12/6/26.
//

import Foundation
import Supabase

/// One shared client for the whole app: auth, database and storage all go through it.
let supabase = SupabaseClient(
    supabaseURL: SupabaseConfig.url!,
    supabaseKey: SupabaseConfig.publishableKey,
    // Report the saved session at launch right away (it refreshes itself if expired),
    // so the app opens signed in instead of flashing the sign-in screen.
    options: SupabaseClientOptions(auth: .init(emitLocalSessionAsInitialSession: true))
)
