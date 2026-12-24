# NextStep

[![Tests](https://github.com/jaebeezy/NextStep/actions/workflows/tests.yml/badge.svg)](https://github.com/jaebeezy/NextStep/actions/workflows/tests.yml)

A job application tracker for iPhone, iPad and Mac. Paste or share a job link, let the on-device model fill in the form, and follow each application from submitted to signed.

Built with SwiftUI, SwiftData, Apple's Foundation Models and Supabase (Postgres).

## What it does

- **Add from a link.** Paste a posting, or share it from another app on iPhone or iPad. Apple's on-device model reads the page and fills in the title, company, location, work mode and pay.
- **Track a timeline.** Log replies, interviews, offers and rejections. The status comes from the timeline, so you never set it by hand.
- **See what's next.** Upcoming shows interviews on a calendar or in a list, and can add them to your own calendar.
- **Learn from it.** Insights shows a Sankey of where applications end up, response and interview rates, how long replies take, and where you lose out.
- **Works offline for reading.** Everything already synced is on the device. Saving changes needs a connection.

## Architecture at a glance

The app is a thin client. Postgres owns the rules, and the device keeps a copy of the data so screens open instantly.

```mermaid
flowchart LR
    subgraph Device["iPhone · iPad · Mac"]
        Share["Share extension<br/>(iPhone, iPad)"]
        App["NextStep app<br/>SwiftUI"]
        Model["On-device model<br/>Foundation Models"]
        Cache[("Local cache<br/>SwiftData")]
    end
    subgraph Supabase
        API["REST API<br/>PostgREST"]
        DB[("Postgres<br/>rules · triggers · RLS")]
        Auth["Auth"]
    end
    Site["Job posting page"]

    Share -- "link" --> App
    Site -- "page text" --> App
    App <--> Model
    App <--> Cache
    App -- "reads and writes" --> API
    API --> DB
    App -- "sign in" --> Auth
```

## Architecture decisions

| Decision | Why | What it costs |
|---|---|---|
| [Business rules live in Postgres](#1-business-rules-live-in-postgres) | One source of truth for every client | Rules are in SQL, and writes need a connection |
| [Status is derived from events](#2-status-is-derived-from-events) | Status and history can't disagree | Needs triggers to stay correct |
| [Reads are local first](#3-reads-are-local-first) | Instant launch, works offline | A sync protocol to get right |
| [Dependencies point inward](#4-dependencies-point-inward) | Testable without a network | More types and mapping |
| [Postings are read on the device](#5-postings-are-read-on-the-device) | Private, and no per-use cost | Needs Apple Intelligence |
| [One target for iPhone and Mac](#6-one-target-for-iphone-and-mac) | One codebase, a native Mac app | A small platform layer |

### 1. Business rules live in Postgres

Logging an application touches a company, an application and an event. If the app sent those as separate requests, a dropped connection could leave half a change behind. Instead, each multi-row write is one database function, so it all happens or none of it does.

```mermaid
sequenceDiagram
    actor User
    participant App as JobStore
    participant Repo as Repository
    participant DB as Postgres

    User->>App: Schedule an interview
    App->>Repo: scheduleRound
    Repo->>DB: schedule_round()
    Note over DB: One transaction
    DB->>DB: Add the round and its event
    DB->>DB: Trigger works out the new status
    DB-->>Repo: Done
    App->>Repo: sync
    Repo->>DB: What changed since last time?
    DB-->>Repo: The application, with its new status
    Repo-->>App: Updated snapshot
    App-->>User: Screen updates
```

Row-level security applies to every table, so a signed-in user can only reach their own rows, even if the client has a bug. Functions that write application data run as the caller, so the same policies cover them.

**Trade-off:** the app waits for the server on every save. In return, it never has to guess the result of a rule, and another client would get the same behavior for free.

### 2. Status is derived from events

An application's status is worked out from the latest meaningful event on its timeline. Nothing in the app sets it directly.

```mermaid
erDiagram
    direction LR
    COMPANY ||--o{ APPLICATION : "has"
    APPLICATION ||--o{ EVENT : "timeline"
    APPLICATION ||--o{ ROUND : "interviews"
    ROUND |o--o{ EVENT : "logged as"
    APPLICATION ||--o{ OFFER : "terms"

    COMPANY {
        uuid id PK
        text name
    }
    APPLICATION {
        uuid id PK
        uuid company_id FK
        text role_title
        text status "set by trigger"
        date applied_on "set by trigger"
        timestamptz deleted_at
    }
    EVENT {
        uuid id PK
        uuid application_id FK
        uuid round_id FK
        text kind
        timestamptz occurred_at
        timestamptz deleted_at
    }
    ROUND {
        uuid id PK
        uuid application_id FK
        int sequence
        text type
        timestamptz scheduled_at
    }
    OFFER {
        uuid id PK
        uuid application_id FK
        int base
        date deadline
    }
```

This is the core of the schema. Every table also has a `user_id` for row-level security. Tables for offer terms, contacts and documents exist, but the app has no screens for them yet.

Removing or moving an event recalculates the status, so fixing a mistake fixes everything that depends on it. The insights use the same events, so they can't disagree with the list.

**The exception is time.** "Ghosted" means no reply after a number of days (21 by default), so it can become true without any row changing. The server sends the number of days, and the device works out ghosting each time it reads the row.

### 3. Reads are local first

Screens read from SwiftData, never directly from the network. A sync then fetches only the rows that changed.

```mermaid
sequenceDiagram
    participant View
    participant Store as JobStore
    participant Repo as CachedApplicationRepository
    participant Disk as SwiftData
    participant API as Supabase

    View->>Store: load()
    Store->>Repo: cached()
    Repo->>Disk: Read
    Repo-->>Store: Snapshot
    Store-->>View: Show it right away
    Store->>Repo: sync(), if older than 30 s
    Repo->>API: Rows changed since cursor - 60 s
    API-->>Repo: Changed and deleted rows
    Repo->>Disk: Apply everything in one save
    Repo-->>Store: New snapshot
    Store-->>View: Update
    Note over Store,API: If the sync fails, the cached data stays on screen
```

Three details make this safe:

- **Soft deletes.** A hard-deleted row just disappears, so the device would never hear about it. A row with `deleted_at` set still syncs.
- **Server time only.** Cursors come from the server's timestamps, so a wrong device clock can't skip changes.
- **A 60-second overlap.** A slow transaction can commit after a sync with an older timestamp. Re-reading a short window catches it, and upserts make the repeats harmless.

**Trade-off:** reading works offline but writing doesn't. Offline writes would need an outbox queue and a conflict policy, which is a lot of machinery for a tracker with one user per account.

### 4. Dependencies point inward

Views and app state know only plain Swift types and a protocol. Supabase and SwiftData are details behind it.

```mermaid
flowchart TB
    Views["Views<br/>SwiftUI"]
    Store["JobStore<br/>@Observable app state"]
    subgraph Domain
        Models["Models and pure logic<br/>ApplicationRules · InsightQueries · UpcomingQueries"]
        RepoPort[["ApplicationRepository<br/>protocol"]]
    end
    subgraph Data
        Cached["CachedApplicationRepository"]
        Local[("SwiftData")]
        RemotePort[["ApplicationRemote<br/>protocol"]]
        Remote["SupabaseApplicationRemote"]
    end
    PG[("Supabase")]

    Views --> Store
    Views --> Models
    Store --> RepoPort
    Store --> Models
    Cached -. implements .-> RepoPort
    Cached --> Local
    Cached --> RemotePort
    Remote -. implements .-> RemotePort
    Remote --> PG
```

Each protocol is a place to swap in a fake. State tests use a mock repository. Sync tests run the real repository against an in-memory SwiftData store and a fake server. Previews run on sample data with no network.

**Trade-off:** the same application exists in three shapes: as sent by the server, as stored on disk, and as used by the views. That's extra mapping code, but a change to a column doesn't reach the UI.

### 5. Postings are read on the device

```mermaid
flowchart TB
    Link["Link"] --> Page["WebPageReader<br/>loads the page"]
    Page --> Text["PostingText<br/>trims it to fit the model"]
    Text --> LLM["PostingModelReader<br/>on-device model"]
    LLM --> Check["PostingExtraction<br/>checks it against the page"]
    Check --> Form["Form, ready to review"]
```

Language models can make things up, so the output is checked. A title, company, location or salary is kept only if it appears on the page. The user reviews the form before saving.

**Trade-off:** without Apple Intelligence nothing is filled in, and the form says why. A server-side model would work on every device, but would add a running cost and send postings to a third party.

### 6. One target for iPhone and Mac

The Mac app is native SwiftUI, not Catalyst, built from the same target. The small differences sit mostly in one file, `Platform.swift`, so most views have no platform checks. The Mac gets a sidebar, menu commands and keyboard shortcuts. The share extension is iPhone and iPad only for now.

More detail on sync, sharing, drafts and account deletion is in [docs/architecture.md](docs/architecture.md).

## Project layout

```
ios/
  NextStep/
    Models/        Domain types and pure logic
    Data/          Repository, SwiftData cache, Supabase remote
    Services/      App state, sign-in, posting importer
    Views/         SwiftUI screens
  NextStepShare/   Share extension
  NextStepTests/   Unit tests
  Shared/          Code used by the app and the extension
supabase/
  migrations/      Schema, triggers, functions, policies
  tests/           Database tests
docs/              Architecture notes
```

## Running it

You need Xcode 26.4 or later. The app targets iOS 26.4 and macOS 26.4.

1. Create the config file:

   ```bash
   cp ios/SupabaseConfig.swift.example ios/NextStep/Supabase/SupabaseConfig.swift
   ```

2. Open `ios/NextStep.xcodeproj` and choose the **NextStep** scheme.

3. Run it in the simulator. To try it without a backend, add `-PreviewData` to the scheme's launch arguments. The app opens signed in, on sample data.

To use your own backend, create a Supabase project and put its URL and publishable key in `SupabaseConfig.swift`. Then link it and push the migrations with the Supabase CLI:

```bash
supabase link
```

```bash
supabase db push --remote
```

To run on a real device, change the signing team, bundle IDs and App Group to your own.

## Tests

Both suites run on GitHub Actions for every push and pull request, and neither touches a real backend.

App tests, using Swift Testing:

```bash
cd ios && xcodebuild test -scheme NextStep -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:NextStepTests
```

Database tests, which apply every migration to an in-memory Postgres (PGlite) and check the triggers, functions and row-level security:

```bash
cd supabase/tests && npm ci && npm test
```
