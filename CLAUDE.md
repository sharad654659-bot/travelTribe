# Travel Tribe

A native iPhone/iPad app for collaborative group travel (SwiftUI, Swift 6, iOS 18+).

## Milestone 1 status

Delivered: a demoable app with three features built end-to-end — **Trips**, **Itinerary**,
and **Expenses** (with full multi-currency split/settlement math) — plus a styled,
navigable placeholder for every other area from the product vision. Verified in the iOS
simulator with seeded sample data.

## Architecture

Split by **buildability**, not by feature. Almost all logic — including `@Observable`
`@MainActor` view models — lives in the pure-Swift `TravelTribeCore` package with no
SwiftUI/SwiftData imports, so it compiles and unit-tests in ~0.5s with no simulator.

```
App/                          # Hand-authored .xcodeproj + tiny @main app target
  TravelTribe.xcodeproj       # Uses filesystem-synchronized groups (Xcode 16)
  TravelTribe/                # TravelTribeApp.swift, Assets — under 10 files
Packages/
  TravelTribeCore/            # ★ PURE Swift — builds & tests with `swift test`, no simulator
    TTFoundation              # Money (Int64 minor units), Currency, Allocator, TTID, CalendarDate, LexoRank, ExchangeRate
    TTDomain                  # Entities as Sendable value types + RecordMetadata + pure merge rules
    TTPermissions             # Role/capability evaluation — one pure function
    TTExpenseEngine           # Splits (4 methods), balances, settlements, reports
    TTItineraryEngine         # Day bucketing, conflict detection, reorder, vote tally, promotion
    TTRepositoryInterfaces    # Protocols only + MutationOutbox; zero implementations
    TTApplication             # @Observable @MainActor view models — MUST NOT import SwiftUI/SwiftData
    TTTestSupport             # In-memory actor fakes, DeterministicIDs, SampleData fixtures
  TravelTribePersistence/     # SwiftData @Model + @ModelActor repos + mappers (needs iOS/macOS SDK)
  TravelTribeUI/              # SwiftUI: TTDesignSystem + feature views (needs iOS SDK)
scripts/verify.sh             # Fast loop: builds + tests Core only, guards TTApplication purity
```

## Non-negotiable invariants (there are tests for each)

- **Money is `Int64` minor units, never `Double`.** Floating point makes `balance == 0`
  never fire. Currency exponents come from a baked-in ISO 4217 table, not `NumberFormatter`.
- **Splits are deterministic.** Weights are built sorted-by-id, never from `Dictionary`
  iteration order, or two devices disagree on who gets the leftover cent. See the
  shuffle-invariance test in `TTExpenseEngineTests`.
- **Splits are computed on the ledger (trip-currency) amount**, and materialized on the
  expense — never recomputed on read. A $90 expense that converts to €81 must split €81, or
  balances won't sum to zero. (`ExpenseDraft.build`.)
- **Exchange rates are snapshotted per-expense at entry**, stored as a rational, never
  re-applied at live rates — otherwise settled debts reappear when rates move.
- **Only value types cross the repository boundary.** SwiftData `@Model` classes never
  leave `TravelTribePersistence`.
- **`TTApplication` never imports SwiftUI/UIKit/SwiftData** — `scripts/verify.sh` enforces
  this so view models stay testable without a simulator.

## Build & test

Fast pure-core loop (no simulator, ~0.5s):

```bash
./scripts/verify.sh
```

SwiftData persistence tests (needs the SDK):

```bash
swift test --package-path Packages/TravelTribePersistence
```

Full app for the simulator:

```bash
xcodebuild -project App/TravelTribe.xcodeproj -scheme TravelTribe \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro' build
```

Test counts at milestone 1: 171 core + 8 persistence, all green.

## What's next (not yet built)

The 17 placeholder areas in the "More" tab — Group Chat, Suggestions (voting UI; the
engine exists), Travel Vault, Photo Gallery, Journal, Live Map, Badges, AI Assistant, Trip
Yearbook — plus real accounts/invitations and a sync backend. The `MutationOutbox`,
`RecordMetadata` (Lamport clock + tombstones), and pure `merge` functions are already in
place so sync drops in without reworking the write paths.
