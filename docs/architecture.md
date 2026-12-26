# NextStep architecture

NextStep is a thin iOS client over a database-centric backend. The business rules live in Postgres:
- the status trigger
- the `log_application` and `update_application` write functions
- the views
- row-level security

The app keeps a local copy of the data on the device, which makes it fast and lets it work offline.

## Layers and dependencies

```mermaid
flowchart TB
    subgraph Presentation["Presentation (SwiftUI)"]
        Views["Views<br/>List · Detail · Add/Edit · Insights"]
    end
    subgraph State
        JobStore["JobStore (@Observable)<br/>stale-while-revalidate"]
    end
    subgraph Domain["Domain (no imports beyond Foundation)"]
        Models["ApplicationSummary · TimelineEvent<br/>ApplicationInput · ApplicationRules"]
        RepoPort[["ApplicationRepository (port)"]]
    end
    subgraph Data
        Cached["CachedApplicationRepository"]
        RemotePort[["ApplicationRemote (port)"]]
        Local[("SwiftData<br/>CachedApplication · CachedEvent · SyncState")]
    end
    subgraph Frameworks["Frameworks & drivers"]
        SupaRemote["SupabaseApplicationRemote<br/>(only Data file importing Supabase)"]
        PG[("Postgres via PostgREST<br/>application_sync · event · RPCs · RLS")]
    end

    Views --> JobStore
    Views --> Models
    JobStore --> RepoPort
    JobStore --> Models
    Cached -. implements .-> RepoPort
    Cached --> RemotePort
    Cached --> Local
    SupaRemote -. implements .-> RemotePort
    SupaRemote --> PG
```

Source-code dependencies point toward the domain:
- Views and `JobStore` know only domain types and the `ApplicationRepository` protocol.
- The data layer implements that protocol (dependency inversion).
- Supabase stays behind its own port, `ApplicationRemote`.

Each port is a seam for testing:
- `JobStoreTests` replace the repository with a mock.
- `CachedApplicationRepositoryTests` run the real repository against an in-memory SwiftData store and a fake remote.

There are three model shapes, each kept in its own layer:

| Shape | Example | Lives in |
|---|---|---|
| Wire (data-transfer types) | `ApplicationSyncRow`, `EventSyncRow`, `ApplicationParams` | Data (decoded from or encoded to PostgREST) |
| Persistence | `CachedApplication`, `CachedEvent`, `SyncState` | Data/Local (SwiftData `@Model`) |
| Domain | `ApplicationSummary`, `TimelineEvent`, `ApplicationInput` | Models (what views and state use) |

## iPhone and Mac

One app target builds for both (`SUPPORTED_PLATFORMS` includes `macosx`): a native SwiftUI Mac app, not Catalyst. Almost every view is shared. `Views/Utilities/Platform.swift` holds the few differences, so views don't need `#if os()`: keyboard and text-entry modifiers (`linkField()`, `numberField()`…), toolbar placements (`.barLeading`, `.barTrailing`), system colors, and wording such as "iPhone" or "Touch and hold".

On Mac:

- The tabs become a sidebar (`.sidebarAdaptable`), and File > New Application (⌘N) and View > Refresh (⌘R) come from `NextStepCommands` through focused values. iPad keyboards get the same shortcuts.
- Sheets get a grouped form and an opening size (`macSheetSize`).
- Upcoming's month calendar is a SwiftUI grid, since `UICalendarView` is iPhone-only. Add to Calendar writes an .ics file (`InterviewCalendarFile`) and opens it in Calendar, since EventKitUI's new-event sheet is iPhone-only too.
- The app is sandboxed with outgoing network access only (`NextStep-macOS.entitlements`). The share extension is iPhone-only for now.

## Composition and sign-in

`AppDependencies.live()` builds everything once, in `NextStepApp`: the store, its repository and remote, the auth model and the posting importer. Screens read them from the environment, so previews use `AppDependencies.preview()` (sample data, no network) and the unit-test run builds nothing at all.

Sign-in has its own port, `AuthClient`, with `SupabaseAuthClient` as the real implementation. `AuthModel` speaks only in the app's own types (`Session`, `SignUpResult`, `SignInError`), so its behaviour is tested against a fake client.

## Settings and deleting the account

The account menu opens `SettingsView`: the signed-in email, the app's version, and Delete Account, as App Store guideline 5.1.1(v) requires. Deleting calls the `delete_account()` database function, which deletes the caller's applications and then their `auth.users` row; every other table cascades from it. It runs as security definer to reach `auth.users`, but only ever for `auth.uid()`. The app then signs out locally, which clears the cache and the draft as a normal sign-out does.

## Reading a job posting link

`JobPostingImporter` fills the form from a posting link, on the device:

1. `WebPageReader` loads the link in an off-screen `WKWebView` (nothing stored), waits for JavaScript pages to settle, and takes the visible text and any schema.org `JobPosting` data.
2. `PostingText` cleans that text and trims it to fit the model's small context window, keeping the top of the page and every line about pay.
3. `PostingModelReader` gives Apple's on-device model (Foundation Models) the page's address and text and has it fill an `@Generable` `ExtractedPosting`: title, level, company, location, work mode, the kind of site (which sets Found via) and pay with its currency and period. It uses greedy sampling, so a page always gets the same answer. A page that doesn't fit is retried with less text.
4. `PostingExtraction` keeps only what the page backs up: titles, companies and locations that appear in its text, and salaries whose numbers do. Level, work mode, site and pay period are taken as the model gives them.

Every field comes from the model, so without Apple Intelligence (an older iPhone, or turned off) nothing is filled, and the form says why. The page reader and the model sit behind protocols, so tests use fakes.

## The Upcoming tab

`UpcomingQueries.agenda` builds the tab from the cached applications and timelines, on the device, so it works offline and needs no server changes. Its interviews are the `round_scheduled` steps. Future ones on a closed timeline (after a rejection, say) are left out; past ones stay, so the calendar shows interview history.

The view shows them on Apple's month calendar (`UICalendarView`, with a dot under each day that has an interview: blue ahead, gray past) or as a list grouped Today, Tomorrow, This Week and Later. The tab's badge counts today's interviews. "Add to Calendar" opens the system's new-event sheet, which needs no calendar permission.

## Sharing a link from another app

`NextStepShare` is a share extension, so NextStep shows up in the share sheet for web pages, and for text with a link in it, which is how some apps share. It's a small card: the page's title and site, and an Add button. It doesn't read the posting or sign in; it leaves the link in `SharedLinkInbox`, which is kept in the App Group (`group.com.jaeyoung.NextStep`) both targets have in their entitlements, and iOS doesn't let a share extension open its app.

The next time the app opens or comes back to the front, it switches to Applications and takes the oldest link into a fresh New Application draft, which reads the posting as if the link had been pasted. If the draft already holds an application, it asks before replacing it. More links wait their turn, one each time the form closes.

## The add form's draft

New applications are added from a sheet on the Applications list. The sheet edits `ApplicationDraftStore.draft`, not state of its own, and the store saves every change through its `DraftStorage` port (`UserDefaultsDraftStorage` in the app: one JSON value on the device). So:

- closing the sheet keeps the draft for the next tap of +
- if iOS ends the app in the background, the draft is still there, and scene storage reopens the sheet at relaunch
- saving, Clear Form, or signing out discards it

The draft keeps its `id`, so a save retried after a relaunch can't log the application twice.

## Reads: local first

1. `JobStore.load()` publishes `repository.cached()` straight away, from disk with no network.
2. It then calls `refresh()`, which always syncs. While one runs, `isSyncing` is true and each tab's subtitle says "Updating…" (`syncStatus()`); after that it says when the last sync finished.
3. If the sync fails, the cached data stays on screen and an error is shown.

Reading is triggered:
- at launch
- when the app returns to the foreground
- by pull-to-refresh
- after every write

## Delta sync

`CachedApplicationRepository.sync()`:

1. **Checks the owner.** The cache belongs to one user. If another user signs in, the cache is wiped first, and `cached()` never shows another account's rows. Signing out also clears it.
2. **Fetches the changes.**
   - Applications come from `application_sync` where `sync_updated_at >= cursor - 60s`.
   - Events come from `event` where `updated_at >= cursor - 60s`.
   - Rows arrive in pages of 500, ordered by change time and then ID.
   - The dashboard stats and funnel are fetched in parallel; they're small, so they're refetched whole.
3. **Applies everything in one save.**
   - Rows are upserted by ID.
   - Rows with `deleted_at` set are removed; a deleted application also takes its events with it.
   - If any request fails, nothing is applied, so the cache and cursors stay exactly as they were.
4. **Advances the cursors** to the largest change time the server returned. The device's clock is never used.

Why each piece is needed:
- **`application_sync` instead of `application_overview`.** The overview view hides deleted rows and has no change time. Its derived fields, such as `last_event_at`, also change when an event is added without touching `application.updated_at`. `sync_updated_at` is the greatest of the application's, company's, profile's and events' `updated_at`, deleted events included.
- **Soft deletes.** A hard-deleted row simply disappears from the server, so the device would never find out. A soft-deleted row comes back with `deleted_at` set.
- **The 60-second overlap.** A write whose transaction started before the last sync but committed after it carries an older timestamp. Re-reading a short window catches it, and upserts make the repeats harmless.

## Writes: online, rules on the server

A write calls the server first. Every write that changes more than one row is a database function, so it happens in one transaction or not at all: `log_application`, `update_application`, `schedule_round`, `update_event` and `delete_event`. Adding a plain step is a single event insert. A forced sync then brings back the result, including the status the trigger derived. The device never guesses the outcome of a business rule.

Offline writes would need three things:
- an outbox queue
- IDs generated on the device (`ApplicationDraft` already does this)
- a conflict policy

## Time-based rules

Ghosting ("applied, no reply in N days") depends on the current time. A cached `display_status` would therefore go stale while the phone is offline. `application_sync` sends `ghost_after_days` instead, and `ApplicationRules.displayStatus` works the status out each time a row is read.

The dashboard stats and funnel are computed on the server and refreshed with every sync.
