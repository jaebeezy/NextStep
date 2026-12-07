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
    supabaseKey: SupabaseConfig.publishableKey
)
