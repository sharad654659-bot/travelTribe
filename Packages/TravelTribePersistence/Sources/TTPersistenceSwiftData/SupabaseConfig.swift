import Foundation

/// The Supabase project's URL and publishable (anon) key. Both are safe to ship
/// client-side by design — Row Level Security, not key secrecy, is the actual access
/// boundary (verified directly against the live project: a non-member is blocked from
/// every trip-scoped table, a member sees their own trips, and a guest is blocked from
/// expenses/settlements specifically — see the migration history for the exact queries).
/// No service_role key is ever referenced here or anywhere else in the app.
public enum SupabaseConfig {
    public static let projectURL = URL(string: "https://fmvvmakuphlrzukalmua.supabase.co")!
    public static let publishableKey = "sb_publishable_dPwu75zgWOVK3CzdeWpamg_-Gyil4Ha"
}
