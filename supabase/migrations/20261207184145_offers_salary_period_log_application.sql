-- =============================================================================
-- NextStep: follow-up to the initial schema
--   * application.salary_period: is the salary per year, month or hour?
--   * offer follows the event timeline: an offer row needs a live
--     'offer_received' event, and accept/decline lives only in events.
--   * log_application(): company (found or created) + application + 'applied'
--     event in one call and one transaction. Safe to retry with the same id.
--   * Security: ownership checks also cover documents and contacts, and the
--     internal status function can no longer be called through the API.
-- =============================================================================


-- -----------------------------------------------------------------------------
-- Salary period
-- -----------------------------------------------------------------------------
alter table public.application
  add column salary_period text not null default 'year'
    check (salary_period in ('year', 'month', 'hour'));


-- -----------------------------------------------------------------------------
-- Offer depends on events
-- -----------------------------------------------------------------------------

-- The decision is the 'offer_accepted' / 'offer_declined' event, not a column.
alter table public.offer drop column decision;

-- One live offer per application; a soft-deleted one no longer blocks a new one.
alter table public.offer drop constraint offer_application_id_key;
create unique index offer_application_uq
  on public.offer (application_id)
  where deleted_at is null;

-- An offer can only be recorded once an 'offer_received' event exists.
create or replace function public.check_offer_has_event()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.deleted_at is null and not exists (
       select 1 from public.event e
        where e.application_id = new.application_id
          and e.kind = 'offer_received'
          and e.deleted_at is null) then
    raise exception 'application % has no offer_received event', new.application_id;
  end if;
  return new;
end;
$$;

create trigger offer_requires_event before insert or update on public.offer
  for each row execute function public.check_offer_has_event();

-- If the last live 'offer_received' event goes away, the offer goes with it.
create or replace function public.event_retire_offer()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if old.kind = 'offer_received' and not exists (
       select 1 from public.event e
        where e.application_id = old.application_id
          and e.kind = 'offer_received'
          and e.deleted_at is null) then
    update public.offer
       set deleted_at = now()
     where application_id = old.application_id
       and deleted_at is null;
  end if;
  return null;
end;
$$;

create trigger event_retire_offer
  after update or delete on public.event
  for each row execute function public.event_retire_offer();


-- -----------------------------------------------------------------------------
-- Ownership guard, extended: documents on applications, contacts on links,
-- and a contact's company.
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

  -- Nested IFs throughout: PL/pgSQL does not short-circuit, and each column
  -- below exists only on the table named in the outer IF.
  if tg_table_name = 'application' then
    if not exists (select 1 from public.company c
                   where c.id = new.company_id and c.user_id = new.user_id) then
      raise exception 'company % does not belong to this user', new.company_id;
    end if;
    if new.resume_id is not null and not exists (
         select 1 from public.document d
          where d.id = new.resume_id and d.user_id = new.user_id) then
      raise exception 'document % does not belong to this user', new.resume_id;
    end if;
    if new.cover_letter_id is not null and not exists (
         select 1 from public.document d
          where d.id = new.cover_letter_id and d.user_id = new.user_id) then
      raise exception 'document % does not belong to this user', new.cover_letter_id;
    end if;
  end if;

  if tg_table_name = 'application_contact' then
    if not exists (select 1 from public.contact ct
                   where ct.id = new.contact_id and ct.user_id = new.user_id) then
      raise exception 'contact % does not belong to this user', new.contact_id;
    end if;
  end if;

  if tg_table_name = 'contact' then
    if new.company_id is not null and not exists (
         select 1 from public.company c
          where c.id = new.company_id and c.user_id = new.user_id) then
      raise exception 'company % does not belong to this user', new.company_id;
    end if;
  end if;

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

create trigger contact_same_owner before insert or update on public.contact
  for each row execute function public.check_same_owner();


-- -----------------------------------------------------------------------------
-- Not an API: this runs with elevated rights and takes any application id.
-- Triggers still call it; signed-in users no longer can.
-- -----------------------------------------------------------------------------
revoke execute on function public.recompute_application_status(uuid)
  from public, anon, authenticated;


-- -----------------------------------------------------------------------------
-- log_application: the iOS "add application" form in one call.
--   Runs as the caller (security invoker), so RLS applies as usual.
--   p_id lets the app pick the id; calling again with the same id returns it
--   without inserting twice, so an offline retry is safe.
-- -----------------------------------------------------------------------------
create or replace function public.log_application(
  p_company_name    text,
  p_role_title      text,
  p_applied_at      timestamptz default now(),
  p_level           text        default null,
  p_location        text        default null,
  p_work_mode       text        default null,
  p_salary_min      integer     default null,
  p_salary_max      integer     default null,
  p_salary_currency text        default 'USD',
  p_salary_period   text        default 'year',
  p_job_url         text        default null,
  p_source          text        default null,
  p_notes           text        default null,
  p_id              uuid        default gen_random_uuid()
)
returns uuid
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_user       uuid := auth.uid();
  v_company_id uuid;
begin
  if v_user is null then
    raise exception 'not signed in';
  end if;

  if exists (select 1 from public.application where id = p_id) then
    return p_id;
  end if;

  select c.id into v_company_id
    from public.company c
   where c.user_id = v_user
     and lower(c.name) = lower(trim(p_company_name))
     and c.deleted_at is null;

  if v_company_id is null then
    insert into public.company (user_id, name)
    values (v_user, trim(p_company_name))
    returning id into v_company_id;
  end if;

  insert into public.application (
    id, user_id, company_id, role_title, level, location, work_mode,
    salary_min, salary_max, salary_currency, salary_period,
    job_url, source, notes)
  values (
    p_id, v_user, v_company_id, trim(p_role_title), p_level, p_location, p_work_mode,
    p_salary_min, p_salary_max, p_salary_currency, p_salary_period,
    p_job_url, p_source, p_notes);

  insert into public.event (user_id, application_id, kind, actor, occurred_at)
  values (v_user, p_id, 'applied', 'me', p_applied_at);

  return p_id;
end;
$$;

revoke execute on function public.log_application(
  text, text, timestamptz, text, text, text, integer, integer,
  text, text, text, text, text, uuid)
  from public, anon;
grant execute on function public.log_application(
  text, text, timestamptz, text, text, text, integer, integer,
  text, text, text, text, text, uuid)
  to authenticated;


-- -----------------------------------------------------------------------------
-- application_overview: add the role details the iOS list shows and sorts by.
-- Same definition as before; new columns are appended at the end, which
-- CREATE OR REPLACE VIEW allows without touching the views built on it.
-- -----------------------------------------------------------------------------
create or replace view public.application_overview
with (security_invoker = true) as
with ev as (
  select
    e.application_id,
    min(e.occurred_at) filter (where e.kind = 'applied')                       as applied_at,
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
  (ev.applied_at < now() - interval '14 days') as is_mature,
  -- appended
  a.location,
  a.work_mode,
  a.salary_min,
  a.salary_max,
  a.salary_currency,
  a.salary_period,
  a.job_url,
  a.notes,
  a.created_at
from public.application a
join public.company c       on c.id = a.company_id
left join ev                on ev.application_id = a.id
left join public.profile p  on p.user_id = a.user_id
where a.deleted_at is null;
