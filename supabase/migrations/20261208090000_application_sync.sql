-- =============================================================================
-- NextStep: delta sync for the iOS on-device cache
--   application_sync: one row per application, deleted ones included, with a
--   change cursor. The app asks for "sync_updated_at >= its last cursor" and
--   upserts (or, when deleted_at is set, removes) each row in its local store.
--
--   * sync_updated_at: the latest change to anything the row is built from:
--     the application, its company, the user's profile, and its events
--     (deleted events included). Adding a note changes last_event_at without
--     touching application.updated_at, so the events must count too.
--   * Soft-deleted applications stay in the view with deleted_at set, so a
--     delete reaches the device.
--   * ghost_after_days is included and display_status is not: ghosting
--     depends on the current time, so the device works it out when it shows
--     a row, and a cached row never goes stale because time passed.
-- Events sync straight from the event table (updated_at, deleted_at).
-- =============================================================================

create view public.application_sync
with (security_invoker = true) as
with ev as (
  select
    e.application_id,
    min(e.occurred_at) filter (where e.deleted_at is null and e.kind = 'applied') as applied_at,
    min(e.occurred_at) filter (where e.deleted_at is null and (e.actor = 'company'
      or e.kind in ('response', 'round_scheduled', 'round_passed', 'round_failed',
                    'offer_received', 'rejected')))                                as first_response_at,
    max(e.occurred_at) filter (where e.deleted_at is null)                         as last_event_at,
    max(e.updated_at)                                                              as events_updated_at
  from public.event e
  group by e.application_id
)
select
  a.id,
  a.user_id,
  c.name                                   as company_name,
  a.role_title,
  a.level,
  a.source,
  a.status,
  ev.applied_at,
  ev.first_response_at,
  extract(epoch from ev.first_response_at - ev.applied_at) / 86400.0 as days_to_response,
  ev.last_event_at,
  a.location,
  a.work_mode,
  a.salary_min,
  a.salary_max,
  a.salary_currency,
  a.salary_period,
  a.job_url,
  a.notes,
  a.created_at,
  coalesce(p.ghost_after_days, 21)         as ghost_after_days,
  a.deleted_at,
  greatest(a.updated_at, c.updated_at, p.updated_at, ev.events_updated_at) as sync_updated_at
from public.application a
left join public.company c  on c.id = a.company_id
left join ev                on ev.application_id = a.id
left join public.profile p  on p.user_id = a.user_id;

revoke all on public.application_sync from public, anon, authenticated;
grant select on public.application_sync to authenticated;
