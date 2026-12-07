-- =============================================================================
-- NextStep: Postgres schema for Supabase
-- Run once in the Supabase SQL editor (or save as a migration).
--
-- Conventions
--   * Every table carries user_id -> auth.users, so row-level security (RLS)
--     can isolate each user's data with one simple policy per table.
--   * ids are UUIDs. The iOS app may generate them itself (offline-first);
--     the default only applies when the client leaves id out.
--   * created_at / updated_at / deleted_at on every table. Sync pulls
--     "updated_at > last_sync"; deletes are soft (deleted_at set) so they sync.
--   * "Enums" are text + CHECK constraints: easy to extend with ALTER TABLE.
--   * application.status is maintained by a trigger from the event timeline.
-- =============================================================================

create extension if not exists pgcrypto;  -- gen_random_uuid() (built in on PG13+, harmless)


-- -----------------------------------------------------------------------------
-- Shared helper: keep updated_at current on every UPDATE
-- -----------------------------------------------------------------------------
create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;


-- -----------------------------------------------------------------------------
-- profile: app-level data about a user (auth.users holds email + login)
-- -----------------------------------------------------------------------------
create table public.profile (
  user_id       uuid primary key references auth.users (id) on delete cascade,
  display_name  text,
  ghost_after_days int not null default 21 check (ghost_after_days between 1 and 365),
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);


-- -----------------------------------------------------------------------------
-- company
-- -----------------------------------------------------------------------------
create table public.company (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null default auth.uid() references auth.users (id) on delete cascade,
  name        text not null check (length(trim(name)) > 0),
  domain      text,                       -- e.g. "stripe.com"; enables dedup later
  industry    text,
  notes       text,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  deleted_at  timestamptz
);

create unique index company_user_name_uq
  on public.company (user_id, lower(name))
  where deleted_at is null;


-- -----------------------------------------------------------------------------
-- document: resume / cover letter versions (file lives in Supabase Storage)
-- -----------------------------------------------------------------------------
create table public.document (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null default auth.uid() references auth.users (id) on delete cascade,
  kind        text not null default 'resume'
              check (kind in ('resume', 'cover_letter', 'portfolio', 'other')),
  label       text not null,              -- e.g. "Resume v3 - backend focus"
  file_path   text,                       -- path inside the storage bucket
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  deleted_at  timestamptz
);


-- -----------------------------------------------------------------------------
-- application: one role you applied to (role details live here)
-- -----------------------------------------------------------------------------
create table public.application (
  id            uuid primary key default gen_random_uuid(),
  user_id       uuid not null default auth.uid() references auth.users (id) on delete cascade,
  company_id    uuid not null references public.company (id) on delete restrict,
  resume_id     uuid references public.document (id) on delete set null,
  cover_letter_id uuid references public.document (id) on delete set null,

  role_title    text not null check (length(trim(role_title)) > 0),
  level         text,                     -- free text: "Senior", "L5", "New grad"
  location      text,
  work_mode     text check (work_mode in ('onsite', 'hybrid', 'remote')),
  salary_min    integer check (salary_min >= 0),
  salary_max    integer check (salary_max >= 0),
  salary_currency text not null default 'USD' check (salary_currency ~ '^[A-Z]{3}$'),
  job_url       text,
  source        text check (source in (
                  'referral', 'linkedin', 'company_site', 'indeed',
                  'recruiter_outreach', 'job_board', 'network', 'other')),

  -- Maintained by trigger from the event timeline. Do not set from the app.
  status        text not null default 'saved' check (status in (
                  'saved', 'applied', 'screening', 'interviewing',
                  'offer', 'accepted', 'declined', 'rejected', 'withdrawn')),
  applied_on    date,                     -- set by trigger from the 'applied' event
  notes         text,

  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  deleted_at    timestamptz,

  constraint salary_range_ok check (
    salary_min is null or salary_max is null or salary_min <= salary_max)
);

create index application_user_idx     on public.application (user_id, updated_at);
create index application_company_idx  on public.application (company_id);
create index application_status_idx   on public.application (user_id, status) where deleted_at is null;


-- -----------------------------------------------------------------------------
-- round: one interview stage of an application
-- -----------------------------------------------------------------------------
create table public.round (
  id              uuid primary key default gen_random_uuid(),
  user_id         uuid not null default auth.uid() references auth.users (id) on delete cascade,
  application_id  uuid not null references public.application (id) on delete cascade,
  sequence        integer not null check (sequence >= 1),
  type            text not null check (type in (
                    'recruiter_screen', 'hiring_manager', 'technical', 'take_home',
                    'system_design', 'behavioral', 'onsite', 'final', 'other')),
  format          text check (format in ('phone', 'video', 'in_person', 'async')),
  scheduled_at    timestamptz,
  duration_min    integer check (duration_min > 0),
  outcome         text not null default 'pending'
                  check (outcome in ('pending', 'passed', 'failed', 'cancelled')),
  prep_notes      text,
  debrief         text,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  deleted_at      timestamptz
);

create unique index round_app_sequence_uq
  on public.round (application_id, sequence)
  where deleted_at is null;
create index round_user_idx on public.round (user_id, updated_at);
create index round_upcoming_idx on public.round (user_id, scheduled_at)
  where outcome = 'pending' and deleted_at is null;


-- -----------------------------------------------------------------------------
-- event: append-only timeline. Drives status and every metric.
--   actor = who acted. The first 'company' event is the first response.
-- -----------------------------------------------------------------------------
create table public.event (
  id              uuid primary key default gen_random_uuid(),
  user_id         uuid not null default auth.uid() references auth.users (id) on delete cascade,
  application_id  uuid not null references public.application (id) on delete cascade,
  round_id        uuid references public.round (id) on delete set null,
  kind            text not null check (kind in (
                    'applied',           -- you submitted the application
                    'response',          -- company reached out (positive / neutral)
                    'round_scheduled',
                    'round_completed',
                    'round_passed',
                    'round_failed',
                    'offer_received',
                    'offer_accepted',
                    'offer_declined',
                    'rejected',
                    'withdrawn',
                    'follow_up',         -- you nudged them
                    'note')),
  actor           text not null default 'me' check (actor in ('me', 'company')),
  occurred_at     timestamptz not null default now(),
  note            text,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  deleted_at      timestamptz,

  constraint round_events_have_round check (
    kind not in ('round_scheduled', 'round_completed', 'round_passed', 'round_failed')
    or round_id is not null)
);

create index event_app_time_idx on public.event (application_id, occurred_at);
create index event_user_idx     on public.event (user_id, updated_at);


-- -----------------------------------------------------------------------------
-- offer: at most one per application
-- -----------------------------------------------------------------------------
create table public.offer (
  id              uuid primary key default gen_random_uuid(),
  user_id         uuid not null default auth.uid() references auth.users (id) on delete cascade,
  application_id  uuid not null unique references public.application (id) on delete cascade,
  base            integer check (base >= 0),
  bonus           integer check (bonus >= 0),
  equity          text,                   -- free text: "0.1% over 4y", "$80k RSU/yr"
  currency        text not null default 'USD' check (currency ~ '^[A-Z]{3}$'),
  deadline        date,
  decision        text not null default 'pending'
                  check (decision in ('pending', 'accepted', 'declined', 'negotiating')),
  notes           text,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  deleted_at      timestamptz
);


-- -----------------------------------------------------------------------------
-- contact + application_contact (many-to-many)
-- -----------------------------------------------------------------------------
create table public.contact (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null default auth.uid() references auth.users (id) on delete cascade,
  company_id  uuid references public.company (id) on delete set null,  -- a referrer may sit elsewhere
  name        text not null,
  title       text,
  email       text,
  linkedin_url text,
  notes       text,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  deleted_at  timestamptz
);

create table public.application_contact (
  id              uuid primary key default gen_random_uuid(),
  user_id         uuid not null default auth.uid() references auth.users (id) on delete cascade,
  application_id  uuid not null references public.application (id) on delete cascade,
  contact_id      uuid not null references public.contact (id) on delete cascade,
  role            text not null default 'other' check (role in (
                    'recruiter', 'hiring_manager', 'interviewer', 'referrer', 'other')),
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  deleted_at      timestamptz,
  unique (application_id, contact_id, role)
);

create index contact_user_idx on public.contact (user_id, updated_at);
create index application_contact_user_idx on public.application_contact (user_id, updated_at);


-- -----------------------------------------------------------------------------
-- updated_at triggers
-- -----------------------------------------------------------------------------
do $$
declare t text;
begin
  foreach t in array array[
    'profile', 'company', 'document', 'application', 'round',
    'event', 'offer', 'contact', 'application_contact']
  loop
    execute format(
      'create trigger %I before update on public.%I
         for each row execute function public.set_updated_at()',
      t || '_set_updated_at', t);
  end loop;
end;
$$;


-- -----------------------------------------------------------------------------
-- Ownership guard: child rows must belong to the same user as their parent.
-- RLS stops reading other users' rows; this stops *pointing at* them.
-- -----------------------------------------------------------------------------
create or replace function public.check_same_owner()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_table_name in ('round', 'event', 'offer', 'application_contact') then
    if not exists (select 1 from public.application a
                   where a.id = new.application_id and a.user_id = new.user_id) then
      raise exception 'application % does not belong to this user', new.application_id;
    end if;
  end if;

  if tg_table_name = 'application' then
    if not exists (select 1 from public.company c
                   where c.id = new.company_id and c.user_id = new.user_id) then
      raise exception 'company % does not belong to this user', new.company_id;
    end if;
  end if;

  -- Nested IF: PL/pgSQL does not short-circuit, and only event has round_id.
  if tg_table_name = 'event' then
    if new.round_id is not null and not exists (
         select 1 from public.round r
          where r.id = new.round_id and r.application_id = new.application_id) then
      raise exception 'round % is not part of application %', new.round_id, new.application_id;
    end if;
  end if;

  return new;
end;
$$;

create trigger application_same_owner before insert or update on public.application
  for each row execute function public.check_same_owner();
create trigger round_same_owner before insert or update on public.round
  for each row execute function public.check_same_owner();
create trigger event_same_owner before insert or update on public.event
  for each row execute function public.check_same_owner();
create trigger offer_same_owner before insert or update on public.offer
  for each row execute function public.check_same_owner();
create trigger application_contact_same_owner before insert or update on public.application_contact
  for each row execute function public.check_same_owner();


-- -----------------------------------------------------------------------------
-- Status derivation: application.status = f(latest meaningful event).
-- Recomputed on any event insert/update/delete, so backdated events and
-- deleted mistakes are handled correctly.
-- -----------------------------------------------------------------------------
create or replace function public.recompute_application_status(p_application_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_kind        text;
  v_round_type  text;
  v_status      text;
  v_applied_on  date;
begin
  select e.kind, r.type
    into v_kind, v_round_type
    from public.event e
    left join public.round r on r.id = e.round_id
   where e.application_id = p_application_id
     and e.deleted_at is null
     and e.kind not in ('note', 'follow_up', 'round_completed')
   order by e.occurred_at desc, e.created_at desc
   limit 1;

  v_status := case v_kind
    when 'applied'         then 'applied'
    when 'response'        then 'screening'
    when 'round_scheduled' then case when v_round_type = 'recruiter_screen'
                                     then 'screening' else 'interviewing' end
    when 'round_passed'    then 'interviewing'
    when 'round_failed'    then 'rejected'
    when 'offer_received'  then 'offer'
    when 'offer_accepted'  then 'accepted'
    when 'offer_declined'  then 'declined'
    when 'rejected'        then 'rejected'
    when 'withdrawn'       then 'withdrawn'
    else 'saved'
  end;

  select min(e.occurred_at)::date
    into v_applied_on
    from public.event e
   where e.application_id = p_application_id
     and e.kind = 'applied'
     and e.deleted_at is null;

  update public.application
     set status = v_status,
         applied_on = v_applied_on
   where id = p_application_id
     and (status is distinct from v_status or applied_on is distinct from v_applied_on);
end;
$$;

create or replace function public.event_recompute_status()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op in ('UPDATE', 'DELETE') then
    perform public.recompute_application_status(old.application_id);
  end if;
  if tg_op in ('INSERT', 'UPDATE') then
    perform public.recompute_application_status(new.application_id);
  end if;
  return null;
end;
$$;

create trigger event_recompute_status
  after insert or update or delete on public.event
  for each row execute function public.event_recompute_status();


-- -----------------------------------------------------------------------------
-- Row-level security: each user sees and writes only their own rows.
-- -----------------------------------------------------------------------------
do $$
declare t text;
begin
  foreach t in array array[
    'company', 'document', 'application', 'round',
    'event', 'offer', 'contact', 'application_contact']
  loop
    execute format('alter table public.%I enable row level security', t);
    execute format(
      'create policy %I on public.%I for all to authenticated
         using ((select auth.uid()) = user_id)
         with check ((select auth.uid()) = user_id)',
      t || '_owner', t);
  end loop;
end;
$$;

alter table public.profile enable row level security;
create policy profile_owner on public.profile for all to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

-- Create a profile row automatically when someone signs up.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.profile (user_id, display_name)
  values (new.id, coalesce(new.raw_user_meta_data ->> 'full_name', split_part(new.email, '@', 1)))
  on conflict (user_id) do nothing;
  return new;
end;
$$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();


-- -----------------------------------------------------------------------------
-- Views for the app and the dashboard.
-- security_invoker = true makes views obey the caller's RLS (PG15+).
-- -----------------------------------------------------------------------------

-- One row per live application, with derived timing + funnel flags.
create view public.application_overview
with (security_invoker = true) as
with ev as (
  select
    e.application_id,
    min(e.occurred_at) filter (where e.kind = 'applied')                       as applied_at,
    -- A response = anything the company did. Kinds that can only come from the
    -- company count even if logged with actor = 'me'.
    min(e.occurred_at) filter (where e.actor = 'company'
      or e.kind in ('response', 'round_scheduled', 'round_passed', 'round_failed',
                    'offer_received', 'rejected'))                             as first_response_at,
    min(e.occurred_at) filter (where (e.actor = 'company'
      or e.kind in ('response', 'round_scheduled', 'round_passed', 'offer_received'))
      and e.kind not in ('rejected', 'round_failed'))                          as first_positive_at,
    bool_or(e.kind in ('round_scheduled', 'round_passed', 'round_completed'))  as had_round,
    bool_or(e.kind = 'offer_received')                                         as had_offer,
    max(e.occurred_at)                                                         as last_event_at
  from public.event e
  where e.deleted_at is null
  group by e.application_id
)
select
  a.id,
  a.user_id,
  a.company_id,
  c.name                                   as company_name,
  a.role_title,
  a.level,
  a.source,
  a.resume_id,
  a.status,
  case
    when a.status = 'applied'
     and ev.first_response_at is null
     and coalesce(ev.last_event_at, a.created_at)
         < now() - make_interval(days => coalesce(p.ghost_after_days, 21))
    then 'ghosted'
    else a.status
  end                                      as display_status,
  ev.applied_at,
  ev.first_response_at,
  ev.first_positive_at,
  extract(epoch from ev.first_response_at - ev.applied_at) / 86400.0 as days_to_response,
  (ev.first_response_at is not null)       as got_response,
  (ev.first_positive_at is not null)       as got_positive_response,
  coalesce(ev.had_round, false)            as reached_interview,
  coalesce(ev.had_offer, false)            as reached_offer,
  ev.last_event_at,
  (ev.applied_at < now() - interval '14 days') as is_mature  -- old enough to judge response rate
from public.application a
join public.company c       on c.id = a.company_id
left join ev                on ev.application_id = a.id
left join public.profile p  on p.user_id = a.user_id
where a.deleted_at is null;

-- Headline numbers for the dashboard tiles (one row per user).
create view public.dashboard_stats
with (security_invoker = true) as
select
  user_id,
  count(*) filter (where applied_at is not null)                              as total_applied,
  count(*) filter (where status in ('applied', 'screening', 'interviewing', 'offer')
                     and display_status <> 'ghosted')                          as active_pipeline,
  round(avg(got_response::int) filter (where is_mature)::numeric, 3)          as response_rate,
  round(avg(got_positive_response::int) filter (where is_mature)::numeric, 3) as positive_response_rate,
  round((percentile_cont(0.5) within group (order by days_to_response))::numeric, 1)
                                                                              as median_days_to_response,
  round(avg(reached_interview::int) filter (where applied_at is not null)::numeric, 3) as interview_rate,
  round(avg(reached_offer::int)     filter (where applied_at is not null)::numeric, 3) as offer_rate,
  count(*) filter (where display_status = 'ghosted')                          as ghosted
from public.application_overview
group by user_id;

-- Response rate by source (mature applications only).
create view public.response_by_source
with (security_invoker = true) as
select
  user_id,
  coalesce(source, 'unknown')                                as source,
  count(*)                                                   as applications,
  round(avg(got_response::int)::numeric, 3)                  as response_rate,
  round(avg(got_positive_response::int)::numeric, 3)         as positive_response_rate,
  round((percentile_cont(0.5) within group (order by days_to_response))::numeric, 1)
                                                             as median_days_to_response
from public.application_overview
where is_mature
group by user_id, coalesce(source, 'unknown');

-- Sankey links: stage-to-stage flow counts. Each row = one band of the diagram.
create view public.funnel_links
with (security_invoker = true) as
-- Every application flows all the way to one end node, so bands always balance.
with s as (
  select
    user_id,
    got_response,
    reached_interview or reached_offer as interviewed,
    reached_offer,
    status,
    display_status,
    case status
      when 'rejected'  then 'Rejected'
      when 'withdrawn' then 'Withdrawn'
      else 'In progress'
    end as exit_label
  from public.application_overview
  where applied_at is not null
),
links as (
  select user_id, 'Applied' as source,
         case when got_response then 'Responded'
              when status = 'withdrawn' then 'Withdrawn'
              when display_status = 'ghosted' then 'Ghosted'
              else 'Awaiting reply' end as target
    from s
  union all
  select user_id, 'Responded',
         case when interviewed then 'Interviewed' else exit_label end
    from s where got_response
  union all
  select user_id, 'Interviewed',
         case when reached_offer then 'Offer' else exit_label end
    from s where interviewed
  union all
  select user_id, 'Offer',
         case status when 'accepted' then 'Accepted'
                     when 'declined' then 'Declined'
                     when 'withdrawn' then 'Withdrawn'
                     else 'Deciding' end
    from s where reached_offer
)
select user_id, source, target, count(*)::int as value
from links
group by user_id, source, target;


-- -----------------------------------------------------------------------------
-- Storage for resumes (optional: run if you upload files).
-- Files go under "<user_id>/<filename>" so the policy can check ownership.
-- -----------------------------------------------------------------------------
-- insert into storage.buckets (id, name, public) values ('documents', 'documents', false);
--
-- create policy "documents_owner" on storage.objects for all to authenticated
--   using (bucket_id = 'documents' and (storage.foldername(name))[1] = (select auth.uid())::text)
--   with check (bucket_id = 'documents' and (storage.foldername(name))[1] = (select auth.uid())::text);
